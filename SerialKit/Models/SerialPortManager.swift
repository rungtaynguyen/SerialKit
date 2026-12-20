import Foundation
import AppKit
import IOKit
import IOKit.serial
import Combine

// MARK: - Serial Port Manager
class SerialPortManager: ObservableObject {
    @Published var availablePorts: [PortInfo] = []
    @Published var isConnected = false
    @Published var isConnecting = false
    @Published var connectionError: String?
    @Published var messages: [SerialMessage] = []
    @Published var stats = SerialStats()
    @Published var dtr = false
    @Published var rts = false
    @Published var cts = false
    @Published var dsr = false
    @Published var isRealtimeLogging = false
    @Published var isSnifferMode = false
    @Published var snifferMessages: [String: SerialMessage] = [:]

    private final class SerialSession {
        let fd: Int32
        let wakeupReadFd: Int32
        let originalAttrs: termios
        let didSaveOriginalAttrs: Bool
        let readFinished = DispatchSemaphore(value: 0)

        private let lock = NSLock()
        private var _isStopping = false
        private var _wakeupWriteFd: Int32
        private var _isClosed = false

        init(fd: Int32, wakeupReadFd: Int32, wakeupWriteFd: Int32, originalAttrs: termios, didSaveOriginalAttrs: Bool) {
            self.fd = fd
            self.wakeupReadFd = wakeupReadFd
            self._wakeupWriteFd = wakeupWriteFd
            self.originalAttrs = originalAttrs
            self.didSaveOriginalAttrs = didSaveOriginalAttrs
        }

        var isStopping: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _isStopping
        }

        /// Immediately flags the session as stopping and wakes up any poll() call via the non-blocking pipe.
        func stop() {
            lock.lock()
            defer { lock.unlock() }
            guard !_isStopping else { return }
            _isStopping = true
            if _wakeupWriteFd >= 0 {
                var byte: UInt8 = 1
                _ = Darwin.write(_wakeupWriteFd, &byte, 1)
            }
        }

        /// Must only be called on `portQueue` AFTER `readLoop` has exited.
        func closeHardware() {
            lock.lock()
            guard !_isClosed else {
                lock.unlock()
                return
            }
            _isClosed = true
            _isStopping = true
            let wfd = _wakeupWriteFd
            _wakeupWriteFd = -1
            lock.unlock()

            // Discard pending TX/RX buffers so close() never stalls in tcdrain()
            tcflush(fd, TCIOFLUSH)

            if didSaveOriginalAttrs {
                var attrs = originalAttrs
                tcsetattr(fd, TCSANOW, &attrs)
            }

            _ = ioctl(fd, TIOCNXCL)
            Darwin.close(fd)

            if wakeupReadFd >= 0 { Darwin.close(wakeupReadFd) }
            if wfd >= 0 { Darwin.close(wfd) }
        }
    }

    private let portQueue = DispatchQueue(label: "com.serialkit.port", qos: .userInitiated)
    private let sessionLock = NSLock()
    private var activeSession: SerialSession?
    private var connectionGeneration: UInt64 = 0
    private var signalTimer: Timer?
    private var logFileHandle: FileHandle?
    private var terminationObserver: NSObjectProtocol?
    var config = SerialConfig()

    init() {
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.disconnect()
            self?.stopRealtimeLogging()
        }
    }

    deinit {
        if let observer = terminationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        signalTimer?.invalidate()
        let session = detachActiveSession()
        session?.stop()
        if let session = session {
            portQueue.async {
                _ = session.readFinished.wait(timeout: .now() + 0.5)
                session.closeHardware()
            }
        }
        try? logFileHandle?.close()
    }

    private func currentSession() -> SerialSession? {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return activeSession
    }

    private func isCurrentSession(_ session: SerialSession) -> Bool {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return activeSession === session
    }

    private func detachActiveSession() -> SerialSession? {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        connectionGeneration &+= 1
        let session = activeSession
        activeSession = nil
        return session
    }

    // MARK: - Port Discovery
    func scanPorts() {
        DispatchQueue.global(qos: .userInitiated).async {
            let ports = self.enumerateSerialPorts()
            DispatchQueue.main.async {
                self.availablePorts = ports
            }
        }
    }

    private func enumerateSerialPorts() -> [PortInfo] {
        var ports: [PortInfo] = []
        let masterPort: mach_port_t = 0

        guard let matchingDict = IOServiceMatching(kIOSerialBSDServiceValue) else {
            return ports
        }

        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(masterPort, matchingDict, &iterator)
        guard result == KERN_SUCCESS else { return ports }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            func getStr(_ key: String) -> String {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? String ?? ""
            }

            let calloutPath = getStr(kIOCalloutDeviceKey)
            guard !calloutPath.isEmpty else { continue }

            let name = getStr(kIOTTYDeviceKey)
            let vendorID = getStr("idVendor")
            let productID = getStr("idProduct")

            // Friendly description
            var desc = ""
            let lower = calloutPath.lowercased()
            if lower.contains("cp210") || lower.contains("slab") { desc = "Silicon Labs CP210x" }
            else if lower.contains("ch34") || lower.contains("wch") { desc = "WCH CH340/CH341" }
            else if lower.contains("ftdi") || lower.contains("usbserial") { desc = "FTDI USB Serial" }
            else if lower.contains("modem") || lower.contains("arduino") { desc = "Arduino / CDC-ACM" }
            else if lower.contains("bluetooth") { desc = "Bluetooth Serial" }
            else { desc = "Serial Device" }

            let port = PortInfo(
                path: calloutPath,
                name: name,
                description: desc,
                vendorID: vendorID,
                productID: productID
            )
            ports.append(port)
        }

        return ports.sorted { $0.path < $1.path }
    }

    // MARK: - Connect / Disconnect
    func connect(config: SerialConfig) {
        let previousSession: SerialSession?
        let generation: UInt64
        sessionLock.lock()
        previousSession = activeSession
        activeSession = nil
        connectionGeneration &+= 1
        generation = connectionGeneration
        sessionLock.unlock()

        previousSession?.stop()
        if let prev = previousSession {
            portQueue.async {
                _ = prev.readFinished.wait(timeout: .now() + 1.0)
                prev.closeHardware()
            }
        }

        self.config = config
        isConnecting = true
        connectionError = nil

        portQueue.async { [weak self] in
            self?.openPort(config: config, generation: generation)
        }
    }

    func disconnect() {
        let sessionToClose = detachActiveSession()
        sessionToClose?.stop()

        let portName = config.port
        let updateUI = {
            self.signalTimer?.invalidate()
            self.signalTimer = nil
            let wasActive = self.isConnected || self.isConnecting || sessionToClose != nil
            self.isConnected = false
            self.isConnecting = false
            self.cts = false
            self.dsr = false
            self.rxBuffer.removeAll()
            if wasActive {
                self.addSystemMessage("Disconnected from \(portName)")
            }
        }

        if Thread.isMainThread {
            updateUI()
        } else {
            DispatchQueue.main.async(execute: updateUI)
        }

        if let session = sessionToClose {
            portQueue.async {
                _ = session.readFinished.wait(timeout: .now() + 1.0)
                session.closeHardware()
            }
        }
    }

    private func handlePortLost(session: SerialSession) {
        let shouldDisconnect: Bool = {
            sessionLock.lock()
            defer { sessionLock.unlock() }
            guard activeSession === session else { return false }
            activeSession = nil
            connectionGeneration &+= 1
            return true
        }()

        guard shouldDisconnect else { return }
        session.stop()

        let portName = config.port
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.signalTimer?.invalidate()
            self.signalTimer = nil
            self.isConnected = false
            self.isConnecting = false
            self.cts = false
            self.dsr = false
            self.rxBuffer.removeAll()
            self.addSystemMessage("Disconnected from \(portName)")
        }

        portQueue.async {
            _ = session.readFinished.wait(timeout: .now() + 1.0)
            session.closeHardware()
        }
    }

    private func isGenerationCurrent(_ generation: UInt64) -> Bool {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return connectionGeneration == generation
    }

    private func openPort(config: SerialConfig, generation: UInt64) {
        guard isGenerationCurrent(generation) else { return }

        // Keep O_NONBLOCK enabled for the entire lifetime of the fd so read/write/close never hang in kernel space
        let fd = open(config.port, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            let err = String(cString: strerror(errno))
            DispatchQueue.main.async {
                guard self.isGenerationCurrent(generation) else { return }
                self.isConnecting = false
                self.connectionError = "Cannot open port: \(err)"
                self.addSystemMessage("Error: \(err)")
            }
            return
        }

        // Exclusive access
        guard ioctl(fd, TIOCEXCL) != -1 else {
            Darwin.close(fd)
            DispatchQueue.main.async {
                guard self.isGenerationCurrent(generation) else { return }
                self.isConnecting = false
                self.connectionError = "Port is in use by another application"
            }
            return
        }

        // Save original attrs
        var originalAttrs = termios()
        let didSaveOriginalAttrs = (tcgetattr(fd, &originalAttrs) == 0)

        // Configure port
        var attrs = didSaveOriginalAttrs ? originalAttrs : termios()
        cfmakeraw(&attrs)

        // Baud rate
        let baud = speed_t(config.baudRate.rawValue)
        cfsetispeed(&attrs, baud)
        cfsetospeed(&attrs, baud)

        // Data bits
        attrs.c_cflag &= ~tcflag_t(CSIZE)
        switch config.dataBits {
        case .five:  attrs.c_cflag |= tcflag_t(CS5)
        case .six:   attrs.c_cflag |= tcflag_t(CS6)
        case .seven: attrs.c_cflag |= tcflag_t(CS7)
        case .eight: attrs.c_cflag |= tcflag_t(CS8)
        }

        // Stop bits
        if config.stopBits == .two {
            attrs.c_cflag |= tcflag_t(CSTOPB)
        } else {
            attrs.c_cflag &= ~tcflag_t(CSTOPB)
        }

        // Parity
        switch config.parity {
        case .none:
            attrs.c_cflag &= ~tcflag_t(PARENB)
        case .even:
            attrs.c_cflag |= tcflag_t(PARENB)
            attrs.c_cflag &= ~tcflag_t(PARODD)
        case .odd:
            attrs.c_cflag |= tcflag_t(PARENB)
            attrs.c_cflag |= tcflag_t(PARODD)
        default:
            attrs.c_cflag &= ~tcflag_t(PARENB)
        }

        // Flow control
        switch config.flowControl {
        case .hardware:
            attrs.c_cflag |= tcflag_t(CRTSCTS)
        case .software:
            attrs.c_iflag |= tcflag_t(IXON | IXOFF)
        case .none:
            attrs.c_cflag &= ~tcflag_t(CRTSCTS)
            attrs.c_iflag &= ~tcflag_t(IXON | IXOFF)
        }

        attrs.c_cflag |= tcflag_t(CREAD | CLOCAL)

        // Darwin <sys/termios.h>: VMIN = 16, VTIME = 17 (non-blocking read; poll() handles waiting)
        attrs.c_cc.16 = 0  // VMIN
        attrs.c_cc.17 = 0  // VTIME

        guard tcsetattr(fd, TCSANOW, &attrs) == 0 else {
            _ = ioctl(fd, TIOCNXCL)
            Darwin.close(fd)
            DispatchQueue.main.async {
                guard self.isGenerationCurrent(generation) else { return }
                self.isConnecting = false
                self.connectionError = "Failed to configure port"
            }
            return
        }

        tcflush(fd, TCIOFLUSH)

        // Create self-pipe to wake up poll() immediately on disconnect
        var pipeFds: [Int32] = [-1, -1]
        guard pipe(&pipeFds) == 0 else {
            _ = ioctl(fd, TIOCNXCL)
            Darwin.close(fd)
            DispatchQueue.main.async {
                guard self.isGenerationCurrent(generation) else { return }
                self.isConnecting = false
                self.connectionError = "Failed to initialize read channel"
            }
            return
        }
        _ = fcntl(pipeFds[0], F_SETFL, O_NONBLOCK)
        _ = fcntl(pipeFds[1], F_SETFL, O_NONBLOCK)

        let session = SerialSession(
            fd: fd,
            wakeupReadFd: pipeFds[0],
            wakeupWriteFd: pipeFds[1],
            originalAttrs: originalAttrs,
            didSaveOriginalAttrs: didSaveOriginalAttrs
        )

        sessionLock.lock()
        guard connectionGeneration == generation else {
            sessionLock.unlock()
            session.closeHardware()
            return
        }
        activeSession = session
        sessionLock.unlock()

        startReading(session: session)

        DispatchQueue.main.async {
            guard self.isCurrentSession(session) else { return }
            self.isConnected = true
            self.isConnecting = false
            self.rxBuffer.removeAll()
            self.stats = SerialStats()
            self.stats.connectedSince = Date()
            self.addSystemMessage("Connected to \(config.port) at \(config.baudRate.rawValue) baud")
            self.startSignalMonitor()
        }
    }

    // MARK: - Reading
    private func startReading(session: SerialSession) {
        let thread = Thread { [weak self] in
            self?.readLoop(session: session)
        }
        thread.name = "SerialKit.ReadThread"
        thread.start()
    }

    private func readLoop(session: SerialSession) {
        defer {
            session.readFinished.signal()
        }

        var buffer = [UInt8](repeating: 0, count: 4096)
        var pfds = [
            pollfd(fd: session.fd, events: Int16(POLLIN), revents: 0),
            pollfd(fd: session.wakeupReadFd, events: Int16(POLLIN), revents: 0)
        ]

        while !session.isStopping {
            pfds[0].revents = 0
            pfds[1].revents = 0

            let ret = Darwin.poll(&pfds, nfds_t(pfds.count), 200)
            if session.isStopping { break }

            if ret < 0 {
                if errno == EINTR { continue }
                handlePortLost(session: session)
                break
            }

            if ret == 0 {
                continue
            }

            // Wakeup pipe triggered -> disconnect requested
            if (pfds[1].revents & Int16(POLLIN | POLLHUP | POLLERR | POLLNVAL)) != 0 {
                break
            }

            if (pfds[0].revents & Int16(POLLIN)) != 0 {
                let n = Darwin.read(session.fd, &buffer, buffer.count)
                if n > 0 {
                    let bytes = Array(buffer.prefix(n))
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self, self.isCurrentSession(session) else { return }
                        self.handleIncoming(bytes: bytes)
                    }
                } else if n == 0 {
                    handlePortLost(session: session)
                    break
                } else {
                    let err = errno
                    if err != EAGAIN && err != EWOULDBLOCK && err != EINTR {
                        handlePortLost(session: session)
                        break
                    }
                }
            }

            if (pfds[0].revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0 {
                handlePortLost(session: session)
                break
            }
        }
    }

    private var rxBuffer: [UInt8] = []

    private func handleIncoming(bytes: [UInt8]) {
        
        if isRealtimeLogging, let handle = logFileHandle {
            do {
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(bytes))
            } catch {
                print("Error write log realtime: \(error)")
            }
        }
        
        rxBuffer.append(contentsOf: bytes)
        stats.rxBytes += bytes.count

        // Split on newlines for display
        while let nlIdx = rxBuffer.firstIndex(of: 0x0A) {
            let lineBytes = Array(rxBuffer.prefix(through: nlIdx))
            rxBuffer.removeFirst(nlIdx + 1)

            let content = String(bytes: lineBytes, encoding: .utf8)?
                .trimmingCharacters(in: .newlines) ?? ""
            if content.isEmpty && lineBytes.count <= 2 { continue }

            let msg = SerialMessage(
                timestamp: Date(),
                direction: .rx,
                content: content,
                rawBytes: lineBytes
            )
            if isSnifferMode && msg.direction == .rx {
                let id = extractSnifferID(from: content)
                snifferMessages[id] = msg
            } else {
                appendMessage(msg)
            }
            stats.rxPackets += 1
        }
    }
    
    private func extractSnifferID(from text: String) -> String {
            let separators = CharacterSet(charactersIn: " :=-\t")
            if let firstWord = text.components(separatedBy: separators).first, !firstWord.isEmpty {
                return firstWord
            }
            return "UNKNOWN"
        }

    // MARK: - Writing
    func send(text: String, eol: EOLMode) {
        var bytes = Array(text.utf8)
        bytes.append(contentsOf: eol.bytes)
        sendBytes(bytes, displayText: text)
    }

    func sendHex(_ hexString: String) {
        let tokens = hexString.trimmingCharacters(in: .whitespaces)
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }

        var bytes: [UInt8] = []
        for token in tokens {
            guard let byte = UInt8(token, radix: 16) else {
                DispatchQueue.main.async {
                    self.addSystemMessage("Invalid HEX token: \(token)")
                }
                return
            }
            bytes.append(byte)
        }
        sendBytes(bytes, displayText: hexString.uppercased())
    }

    private func sendBytes(_ bytes: [UInt8], displayText: String) {
        guard let session = currentSession(), isConnected else { return }

        portQueue.async { [weak self] in
            guard let self = self, !session.isStopping, self.isCurrentSession(session) else { return }

            var totalWritten = 0
            var writeError: Int32 = 0

            while totalWritten < bytes.count && !session.isStopping {
                let remaining = bytes.count - totalWritten
                let n: Int = bytes.withUnsafeBytes { rawBuf in
                    guard let base = rawBuf.baseAddress else { return -1 }
                    return Darwin.write(session.fd, base.advanced(by: totalWritten), remaining)
                }

                if n > 0 {
                    totalWritten += n
                } else if n < 0 {
                    let err = errno
                    if err == EINTR { continue }
                    if err == EAGAIN || err == EWOULDBLOCK {
                        var pfds = [
                            pollfd(fd: session.fd, events: Int16(POLLOUT), revents: 0),
                            pollfd(fd: session.wakeupReadFd, events: Int16(POLLIN), revents: 0)
                        ]
                        let ret = Darwin.poll(&pfds, nfds_t(pfds.count), 1000)
                        if session.isStopping || (pfds[1].revents & Int16(POLLIN | POLLHUP | POLLERR | POLLNVAL)) != 0 {
                            return
                        }
                        if ret <= 0 {
                            writeError = ETIMEDOUT
                            break
                        }
                        if (pfds[0].revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0 {
                            writeError = EIO
                            break
                        }
                        continue
                    }
                    writeError = err
                    break
                } else {
                    writeError = EIO
                    break
                }
            }

            if session.isStopping { return }

            DispatchQueue.main.async {
                if writeError == 0 && totalWritten == bytes.count {
                    let msg = SerialMessage(
                        timestamp: Date(),
                        direction: .tx,
                        content: displayText,
                        rawBytes: bytes
                    )
                    self.appendMessage(msg)
                    self.stats.txBytes += bytes.count
                    self.stats.txPackets += 1
                } else if writeError != 0 {
                    self.stats.errors += 1
                    self.addSystemMessage("Write error: \(String(cString: strerror(writeError)))")
                }
            }
        }
    }

    // MARK: - Signal Lines
    func setDTR(_ on: Bool) {
        dtr = on
        guard let session = currentSession() else { return }
        portQueue.async { [weak self] in
            guard let self = self, !session.isStopping, self.isCurrentSession(session) else { return }
            var flags: Int32 = TIOCM_DTR
            _ = ioctl(session.fd, on ? TIOCMBIS : TIOCMBIC, &flags)
        }
    }

    func setRTS(_ on: Bool) {
        rts = on
        guard let session = currentSession() else { return }
        portQueue.async { [weak self] in
            guard let self = self, !session.isStopping, self.isCurrentSession(session) else { return }
            var flags: Int32 = TIOCM_RTS
            _ = ioctl(session.fd, on ? TIOCMBIS : TIOCMBIC, &flags)
        }
    }

    private func startSignalMonitor() {
        signalTimer?.invalidate()
        signalTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.updateSignals()
        }
    }

    private func updateSignals() {
        guard let session = currentSession() else { return }
        portQueue.async { [weak self] in
            guard let self = self, !session.isStopping, self.isCurrentSession(session) else { return }
            var flags: Int32 = 0
            if ioctl(session.fd, TIOCMGET, &flags) == 0 {
                let newCTS = (flags & TIOCM_CTS) != 0
                let newDSR = (flags & TIOCM_DSR) != 0
                DispatchQueue.main.async {
                    guard self.isCurrentSession(session) else { return }
                    if self.cts != newCTS { self.cts = newCTS }
                    if self.dsr != newDSR { self.dsr = newDSR }
                }
            }
        }
    }

    // MARK: - Helpers
    private func appendMessage(_ msg: SerialMessage) {
        messages.append(msg)
        if messages.count > 5000 {
            messages.removeFirst(messages.count - 5000)
        }
    }

    func addSystemMessage(_ text: String) {
        let msg = SerialMessage(
            timestamp: Date(),
            direction: .system,
            content: text,
            rawBytes: []
        )
        appendMessage(msg)
    }

    func clearMessages() {
        messages.removeAll()
        snifferMessages.removeAll()
    }

    func exportLog() -> String {
        var out = "SerialKit Log — \(Date())\n"
        out += "Port: \(config.port) @ \(config.baudRate.rawValue)\n"
        out += String(repeating: "─", count: 60) + "\n\n"
        for m in messages {
            let dir = m.direction == .rx ? "RX" : m.direction == .tx ? "TX" : "SYS"
            out += "[\(m.formattedTime)] \(dir)  \(m.content)\n"
        }
        return out
    }


// MARK: - Raw File Logging
    func startRealtimeLogging(to url: URL) throws {
        // Tạo file trống nếu chưa có
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: nil)
        }
        logFileHandle = try FileHandle(forWritingTo: url)
        DispatchQueue.main.async { self.isRealtimeLogging = true }
    }

    func stopRealtimeLogging() {
        try? logFileHandle?.close()
        logFileHandle = nil
        DispatchQueue.main.async { self.isRealtimeLogging = false }
    }

    func getAllRawData() -> Data {
        var data = Data()
        for msg in messages where msg.direction == .rx {
            data.append(contentsOf: msg.rawBytes)
        }
        return data
    }
}
