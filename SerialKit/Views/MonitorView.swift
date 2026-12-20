import SwiftUI

struct MonitorView: View {
    @ObservedObject var serial: SerialPortManager
    
    // States cho Toolbar
    @State private var mainViewMode = 0 // 0: Messages Log, 1: Hex Dump
    @State private var rightPanelMode = 0 // 0: Multi Send, 1: Macros
    
    // States cho Message Log
    @State private var showTimestamp = true
    @State private var autoScroll = true
    @State private var filterText = ""
    @State private var showRX = true
    @State private var showTX = true
    @State private var showSys = true
    @State private var displayMode: DisplayMode = .ascii

    enum DisplayMode: String, CaseIterable {
        case ascii = "ASCII"
        case hex = "HEX"
        case both = "Both"
    }

    var filteredMessages: [SerialMessage] {
        serial.messages.filter { msg in
            let dirOK: Bool
            switch msg.direction {
            case .rx:     dirOK = showRX
            case .tx:     dirOK = showTX
            case .system: dirOK = showSys
            }
            guard dirOK else { return false }
            if filterText.isEmpty { return true }
            return msg.content.localizedCaseInsensitiveContains(filterText)
        }
    }
    
    // MARK: - File Handling Functions
    func selectRealtimeLogFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "serial_realtime_\(Int(Date().timeIntervalSince1970)).raw"
        panel.message = "Chọn nơi lưu file Raw Data Realtime"
        panel.begin { response in
            if response == .OK, let url = panel.url {
                do {
                    try serial.startRealtimeLogging(to: url)
                } catch {
                    print("Lỗi tạo file realtime: \(error)")
                    serial.isRealtimeLogging = false
                }
            } else {
                serial.isRealtimeLogging = false // User huỷ
            }
        }
    }

    func saveAllRawData() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "serial_dump_\(Int(Date().timeIntervalSince1970)).raw"
        panel.message = "Lưu toàn bộ Raw Data nhận được (RX)"
        panel.begin { response in
            if response == .OK, let url = panel.url {
                let data = serial.getAllRawData()
                try? data.write(to: url)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // MARK: - Main Toolbar
            HStack(spacing: 12) {
                // View Switcher (Log / Hex)
                Picker("", selection: $mainViewMode) {
                    Text("Messages Log").tag(0)
                    Text("Hex Dump").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 200)

                Divider().frame(height: 20)
                

                if mainViewMode == 0 {
                    // Filters & Display config (Chỉ hiện ở mode Log)
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 12))
                        TextField("Filter…", text: $filterText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                        if !filterText.isEmpty {
                            Button { filterText = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(.separator, lineWidth: 0.5))
                    .frame(maxWidth: 180)

                    Divider().frame(height: 20)
                    
                    Toggle(isOn: $serial.isSnifferMode) {
                        HStack(spacing: 4) {
                            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                            Text("Sniffer Mode")
                        }
                    }
                    .toggleStyle(.button)
                    .buttonStyle(.bordered)
                    .tint(serial.isSnifferMode ? .purple : .secondary)
                    .controlSize(.small)
                    .help("Overwrite data (To view Telemetry)")

                    FilterChip(label: "RX", color: .blue, isOn: $showRX)
                    FilterChip(label: "TX", color: .green, isOn: $showTX)
                    FilterChip(label: "SYS", color: .orange, isOn: $showSys)

                    Divider().frame(height: 20)

                    Picker("", selection: $displayMode) {
                        ForEach(DisplayMode.allCases, id: \.self) { m in Text(m.rawValue).tag(m) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }

                Spacer()

                // MARK: - Save Raw & Options
                if mainViewMode == 0 {
                    // Nút Save All Raw
                    Button {
                        saveAllRawData()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.arrow.down.fill")
                            Text("Save All Raw")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .font(.system(size: 11))
                    .disabled(serial.messages.isEmpty)
                    .help("Xuất toàn bộ Raw Data hiện có ra file")

                    // Toggle Realtime Logging
                    Toggle(isOn: Binding(
                        get: { serial.isRealtimeLogging },
                        set: { val in
                            if val {
                                selectRealtimeLogFile()
                            } else {
                                serial.stopRealtimeLogging()
                            }
                        }
                    )) {
                        Text("Realtime Save")
                    }
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .help("Lưu dữ liệu vào file ngay lập tức khi nhận được")

                    Divider().frame(height: 20)

                    Toggle(isOn: $showTimestamp) { Image(systemName: "clock").font(.system(size: 12)) }
                        .toggleStyle(.button).buttonStyle(.borderless).help("Show timestamps")
                    Toggle(isOn: $autoScroll) { Image(systemName: "arrow.down.to.line").font(.system(size: 12)) }
                        .toggleStyle(.button).buttonStyle(.borderless).help("Auto scroll")
                    
                    Text("\(filteredMessages.count) msgs")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            // MARK: - Workspace
            HSplitView {
                // CỘT TRÁI: Hiển thị Data (Log hoặc Hex Dump)
                VStack(spacing: 0) {
                    if serial.messages.isEmpty {
                        EmptyMonitorView(isConnected: serial.isConnected)
                    } else {
                        if mainViewMode == 0 {
                            // 1. Message Log View
                            if serial.isSnifferMode {
                                // HIỂN THỊ CHẾ ĐỘ SNIFFER (Ghi đè)
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 0) {
                                        // Sort theo Key (ID) để danh sách không bị nhảy lung tung khi update
                                        ForEach(serial.snifferMessages.keys.sorted(), id: \.self) { key in
                                            if let msg = serial.snifferMessages[key] {
                                                MessageRow(message: msg, showTimestamp: showTimestamp, displayMode: displayMode)
                                                    // Thêm hiệu ứng chớp nhẹ khi data được update
                                                    .id("\(key)-\(msg.timestamp.timeIntervalSince1970)")
                                                    .transition(.opacity)
                                            }
                                        }
                                    }.padding(.vertical, 4)
                                }
                                .background(Color(nsColor: .textBackgroundColor))
                                .animation(.easeIn(duration: 0.1), value: serial.snifferMessages.count)

                            } else {
                                // HIỂN THỊ CHẾ ĐỘ SCROLL TUẦN TỰ BÌNH THƯỜNG
                                ScrollViewReader { proxy in
                                    ScrollView {
                                        LazyVStack(alignment: .leading, spacing: 0) {
                                            ForEach(filteredMessages) { msg in
                                                MessageRow(message: msg, showTimestamp: showTimestamp, displayMode: displayMode)
                                                    .id(msg.id)
                                            }
                                        }.padding(.vertical, 4)
                                    }
                                    .background(Color(nsColor: .textBackgroundColor))
                                    .onChange(of: serial.messages.count) { _ in
                                        if autoScroll, let last = filteredMessages.last {
                                            withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(last.id, anchor: .bottom) }
                                        }
                                    }
                                }
                            }
                        } else {
                            // 2. Hex Dump View
                            IntegratedHexView(serial: serial)
                        }
                    }
                }
                .frame(minWidth: 400)

                // CỘT PHẢI: Panel thao tác (Send hoặc Macros)
                VStack(spacing: 0) {
                    // Header của cột phải
                    Picker("", selection: $rightPanelMode) {
                        Text("Multi Send").tag(0)
                        Text("Macros").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(10)
                    .background(.bar)
                    
                    Divider()
                    
                    if rightPanelMode == 0 {
                        MultiQuickSendPanel(serial: serial)
                    } else {
                        IntegratedMacrosPanel(serial: serial)
                    }
                }
                .frame(minWidth: 280, idealWidth: 320, maxWidth: 450)
                .background(Color(nsColor: .windowBackgroundColor))
            }
        }
    }
}

// MARK: - Integrated Hex Dump View (Gộp từ HexView cũ)
struct IntegratedHexView: View {
    @ObservedObject var serial: SerialPortManager
    @State private var bytesPerRow: Int = 16
    @State private var showASCII = true

    var rxMessages: [SerialMessage] {
        serial.messages.filter { $0.direction != .system && !$0.rawBytes.isEmpty }
    }
    var allBytes: [(UInt8, SerialMessage.Direction)] {
        rxMessages.flatMap { m in m.rawBytes.map { ($0, m.direction) } }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Bytes per row:")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Picker("", selection: $bytesPerRow) {
                    Text("8").tag(8); Text("16").tag(16); Text("32").tag(32)
                }.frame(width: 60).labelsHidden().controlSize(.small)
                
                Toggle("ASCII", isOn: $showASCII).toggleStyle(.checkbox).font(.system(size: 11))
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor))
            
            Divider()
            
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Text("Offset").frame(width: 70, alignment: .leading)
                        ForEach(0..<bytesPerRow, id: \.self) { i in
                            Text(String(format: "%02X", i)).frame(width: i % 8 == 7 ? 32 : 24, alignment: .center)
                        }
                        if showASCII {
                            Spacer().frame(width: 16)
                            Text("ASCII").frame(alignment: .leading)
                        }
                    }
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Color(nsColor: .controlBackgroundColor))

                    Divider()

                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(stride(from: 0, to: allBytes.count, by: bytesPerRow)), id: \.self) { rowStart in
                            HexRow(
                                offset: rowStart,
                                bytes: Array(allBytes[rowStart..<min(rowStart + bytesPerRow, allBytes.count)]),
                                bytesPerRow: bytesPerRow,
                                showASCII: showASCII
                            )
                        }
                    }.padding(.horizontal, 16)
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
    }
}

// MARK: - Integrated Macros Panel (Gộp từ MacrosView cũ)
struct IntegratedMacrosPanel: View {
    @ObservedObject var serial: SerialPortManager
    @State private var macros: [Macro] = []
    @State private var isEditing = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(isEditing ? "Done" : "Edit") { withAnimation { isEditing.toggle() } }
                    .buttonStyle(.borderless).font(.system(size: 12))
                Spacer()
                Button {
                    withAnimation { macros.append(Macro(name: "New Macro", command: "", mode: "ASCII")) }
                } label: { Image(systemName: "plus") }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            
            Divider()
            
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach($macros) { $macro in
                        MacroSideCard(macro: $macro, isEditing: isEditing, isConnected: serial.isConnected) {
                            executeMacro(macro)
                        } onDelete: {
                            withAnimation { macros.removeAll { $0.id == macro.id } }
                        }
                    }
                }
                .padding(14)
            }
        }
        .onChange(of: macros) { _ in saveMacros() }
        .onAppear(perform: loadMacros)
    }
    
    func executeMacro(_ macro: Macro) {
        guard serial.isConnected else { return }
        if macro.mode == "HEX" { serial.sendHex(macro.command) }
        else { serial.send(text: macro.command, eol: .crlf) }
    }
    
    func saveMacros() {
        if let encoded = try? JSONEncoder().encode(macros) { UserDefaults.standard.set(encoded, forKey: "SavedMacros") }
    }
    
    func loadMacros() {
        if let data = UserDefaults.standard.data(forKey: "SavedMacros"),
           let decoded = try? JSONDecoder().decode([Macro].self, from: data) { macros = decoded }
        if macros.isEmpty {
            macros = [Macro(name: "Reset Module", command: "AT+RST", mode: "ASCII"), Macro(name: "Get Version", command: "AT+GMR", mode: "ASCII")]
        }
    }
}

struct MacroSideCard: View {
    @Binding var macro: Macro
    let isEditing: Bool
    let isConnected: Bool
    let onExecute: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            if isEditing {
                Button(action: onDelete) { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                    .buttonStyle(.plain)
            }
            
            VStack(alignment: .leading, spacing: 6) {
                if isEditing {
                    TextField("Name", text: $macro.name).font(.system(size: 12, weight: .semibold)).textFieldStyle(.roundedBorder)
                    TextField("Command", text: $macro.command).font(.system(size: 11, design: .monospaced)).textFieldStyle(.roundedBorder)
                    Picker("Mode", selection: $macro.mode) {
                        Text("ASCII").tag("ASCII"); Text("HEX").tag("HEX")
                    }.pickerStyle(.segmented).controlSize(.small)
                } else {
                    Text(macro.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(macro.command.isEmpty ? "—" : macro.command)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary).lineLimit(2)
                }
            }
            
            Spacer()
            
            if !isEditing {
                Button(action: onExecute) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(!isConnected ? Color.secondary.opacity(0.5) : Color.blue, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!isConnected)
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator, lineWidth: 0.5))
    }
}

// MARK: - Multi Quick Send Panel (Cột bên phải)
struct MultiCommand: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String = ""
    var modeId: String = "ASCII"
    var eolId: String = "CR+LF"

    var mode: SendMode {
        get { SendMode(rawValue: modeId) ?? .ascii }
        set { modeId = newValue.rawValue }
    }
    var eol: EOLMode {
        get { EOLMode(rawValue: eolId) ?? .crlf }
        set { eolId = newValue.rawValue }
    }
    static func == (lhs: MultiCommand, rhs: MultiCommand) -> Bool {
        lhs.id == rhs.id && lhs.text == rhs.text && lhs.modeId == rhs.modeId && lhs.eolId == rhs.eolId
    }
}

struct MultiQuickSendPanel: View {
    @ObservedObject var serial: SerialPortManager
    @State private var commands: [MultiCommand] = []

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach($commands) { $cmd in
                    CommandCardRow(serial: serial, cmd: $cmd) { removeCommand(id: cmd.id) }
                }
                Button {
                    withAnimation { commands.append(MultiCommand()) }
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.dashed")
                        Text("Add Command").font(.system(size: 12, weight: .medium))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .foregroundStyle(.blue)
                    .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.blue.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [5])))
                }.buttonStyle(.plain)
            }.padding(14)
        }
        .onChange(of: commands) { _ in saveCommands() }
        .onAppear(perform: loadCommands)
    }

    func removeCommand(id: UUID) {
        withAnimation {
            commands.removeAll { $0.id == id }
            if commands.isEmpty { commands.append(MultiCommand()) }
        }
    }
    func saveCommands() { if let encoded = try? JSONEncoder().encode(commands) { UserDefaults.standard.set(encoded, forKey: "MultiQuickCommands") } }
    func loadCommands() {
        if let data = UserDefaults.standard.data(forKey: "MultiQuickCommands"), let decoded = try? JSONDecoder().decode([MultiCommand].self, from: data) { commands = decoded }
        if commands.isEmpty { commands = [MultiCommand(), MultiCommand(), MultiCommand()] }
    }
}

struct CommandCardRow: View {
    @ObservedObject var serial: SerialPortManager
    @Binding var cmd: MultiCommand
    let onDelete: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("", selection: $cmd.mode) {
                    ForEach(SendMode.allCases) { m in Text(m.rawValue).tag(m) }
                }.pickerStyle(.menu).frame(width: 70).labelsHidden().controlSize(.small)

                if cmd.mode == .ascii {
                    Picker("EOL", selection: $cmd.eol) {
                        ForEach(EOLMode.allCases) { e in Text(e.rawValue).tag(e) }
                    }.frame(width: 70).labelsHidden().controlSize(.small)
                }
                Spacer()
                Button(action: onDelete) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.tertiary).padding(4) }
                    .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                TextField(cmd.mode == .ascii ? "Command..." : "HEX...", text: $cmd.text)
                    .textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced))
                    .onSubmit { doSend() }
                Button { doSend() } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 5)
                        .background((!serial.isConnected || cmd.text.isEmpty) ? Color.secondary.opacity(0.5) : Color.blue, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain).disabled(!serial.isConnected || cmd.text.isEmpty)
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator, lineWidth: 0.5))
    }
    
    func doSend() {
        let trimmed = cmd.text.trimmingCharacters(in: .whitespaces)
        guard serial.isConnected, !trimmed.isEmpty else { return }
        if cmd.mode == .ascii { serial.send(text: trimmed, eol: cmd.eol) } else { serial.sendHex(trimmed) }
    }
}

// MARK: - Các Component dùng chung (Row, HexBytes, Chip, v.v.)
// (Vẫn giữ nguyên các struct MessageRow, HexBytesView, FilterChip, EmptyMonitorView, HexRow từ trước)

struct MessageRow: View {
    let message: SerialMessage
    let showTimestamp: Bool
    let displayMode: MonitorView.DisplayMode
    @State private var isHovered = false

    var dirColor: Color { message.direction == .rx ? .blue : (message.direction == .tx ? .green : .orange) }
    var dirLabel: String { message.direction == .rx ? "RX" : (message.direction == .tx ? "TX" : "•") }
    var contentColor: Color { message.direction == .rx ? .primary : (message.direction == .tx ? Color(red: 0.2, green: 0.7, blue: 0.3) : .orange) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle().fill(dirColor.opacity(0.6)).frame(width: 2)
            HStack(alignment: .top, spacing: 8) {
                if showTimestamp {
                    Text(message.formattedTime).font(.system(size: 11, design: .monospaced)).foregroundStyle(.tertiary).frame(width: 88, alignment: .leading).padding(.top, 1)
                }
                Text(dirLabel).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(dirColor).frame(width: 22, alignment: .center).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    switch displayMode {
                    case .ascii: Text(message.content.isEmpty ? "(empty)" : message.content).font(.system(size: 13, design: .monospaced)).foregroundStyle(message.content.isEmpty ? Color.secondary : contentColor).textSelection(.enabled)
                    case .hex: HexBytesView(bytes: message.rawBytes, direction: message.direction)
                    case .both:
                        Text(message.content.isEmpty ? "(empty)" : message.content).font(.system(size: 13, design: .monospaced)).foregroundStyle(contentColor).textSelection(.enabled)
                        if !message.rawBytes.isEmpty { HexBytesView(bytes: message.rawBytes, direction: message.direction).padding(.top, 1) }
                    }
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).padding(.vertical, 5)
        }.background(isHovered ? Color.primary.opacity(0.04) : Color.clear).onHover { isHovered = $0 }
    }
}

struct HexBytesView: View {
    let bytes: [UInt8]
    let direction: SerialMessage.Direction
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(bytes.enumerated()), id: \.offset) { i, byte in
                    Text(String(format: "%02X", byte)).font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(direction == .rx ? Color.cyan.opacity(0.85) : Color.green.opacity(0.85))
                        .padding(.trailing, i % 8 == 7 ? 10 : 3)
                }
            }
        }
    }
}

struct FilterChip: View {
    let label: String
    let color: Color
    @Binding var isOn: Bool
    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 4) {
                Circle().fill(isOn ? color : Color.secondary.opacity(0.3)).frame(width: 6, height: 6)
                Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(isOn ? color : .secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(isOn ? color.opacity(0.1) : Color.clear, in: Capsule())
            .overlay(Capsule().stroke(isOn ? AnyShapeStyle(color.opacity(0.3)) : AnyShapeStyle(.separator), lineWidth: 0.5))
        }.buttonStyle(.plain)
    }
}

struct EmptyMonitorView: View {
    let isConnected: Bool
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: isConnected ? "waveform" : "cable.connector.slash").font(.system(size: 48, weight: .thin)).foregroundStyle(.quaternary)
            Text(isConnected ? "Waiting for data…" : "Not connected").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: .textBackgroundColor))
    }
}

struct HexRow: View {
    let offset: Int
    let bytes: [(UInt8, SerialMessage.Direction)]
    let bytesPerRow: Int
    let showASCII: Bool

    var body: some View {
        HStack(spacing: 0) {
            Text(String(format: "%06X", offset)).foregroundStyle(.tertiary).frame(width: 70, alignment: .leading)
            ForEach(0..<bytesPerRow, id: \.self) { i in
                if i < bytes.count {
                    Text(String(format: "%02X", bytes[i].0)).foregroundStyle(bytes[i].1 == .rx ? Color.blue : Color.green).frame(width: i % 8 == 7 ? 32 : 24, alignment: .center)
                } else {
                    Text("  ").frame(width: i % 8 == 7 ? 32 : 24)
                }
            }
            if showASCII {
                Spacer().frame(width: 16)
                HStack(spacing: 0) {
                    ForEach(bytes.indices, id: \.self) { i in
                        let b = bytes[i].0
                        Text(b >= 32 && b < 127 ? String(UnicodeScalar(b)) : "·").foregroundStyle(b >= 32 && b < 127 ? Color.purple : Color.secondary)
                    }
                }
            }
        }.padding(.vertical, 2).font(.system(size: 12, design: .monospaced))
    }
}
