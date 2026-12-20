import Foundation
import Combine

// MARK: - Port Info
struct PortInfo: Identifiable, Hashable {
    let id = UUID()
    let path: String
    let name: String
    let description: String
    let vendorID: String
    let productID: String

    var displayName: String { name.isEmpty ? path : name }
    var isUSB: Bool { path.contains("usb") || path.contains("USB") || path.contains("modem") }
}

// MARK: - Message
struct SerialMessage: Identifiable {
    let id = UUID()
    let timestamp: Date
    let direction: Direction
    let content: String
    let rawBytes: [UInt8]

    enum Direction {
        case rx, tx, system
    }

    var hexString: String {
        rawBytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    var asciiDisplay: String {
        rawBytes.map { b -> Character in
            let s = UnicodeScalar(b)
            return (b >= 32 && b < 127) ? Character(s) : "·"
        }.map(String.init).joined()
    }

    var formattedTime: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f.string(from: timestamp)
    }
}

// MARK: - Baud Rate
enum BaudRate: Int, CaseIterable, Identifiable {
    case b1200 = 1200, b2400 = 2400, b4800 = 4800, b9600 = 9600
    case b19200 = 19200, b38400 = 38400, b57600 = 57600
    case b115200 = 115200, b230400 = 230400, b460800 = 460800
    case b921600 = 921600, b1000000 = 1000000, b2000000 = 2000000

    var id: Int { rawValue }
    var label: String {
        rawValue >= 1_000_000
            ? String(format: "%.1f Mbps", Double(rawValue) / 1_000_000)
            : rawValue >= 1000
                ? "\(rawValue / 1000)k"
                : "\(rawValue)"
    }
}

// MARK: - Data Bits
enum DataBits: Int, CaseIterable, Identifiable {
    case five = 5, six = 6, seven = 7, eight = 8
    var id: Int { rawValue }
    var label: String { "\(rawValue)" }
}

// MARK: - Stop Bits
enum StopBits: String, CaseIterable, Identifiable {
    case one = "1", oneAndHalf = "1.5", two = "2"
    var id: String { rawValue }
}

// MARK: - Parity
enum Parity: String, CaseIterable, Identifiable {
    case none = "None", even = "Even", odd = "Odd", mark = "Mark", space = "Space"
    var id: String { rawValue }
}

// MARK: - Flow Control
enum FlowControl: String, CaseIterable, Identifiable {
    case none = "None"
    case hardware = "RTS/CTS"
    case software = "XON/XOFF"
    var id: String { rawValue }
}

// MARK: - EOL Mode
enum EOLMode: String, CaseIterable, Identifiable {
    case none = "None", cr = "CR", lf = "LF", crlf = "CR+LF"
    var id: String { rawValue }
    var bytes: [UInt8] {
        switch self {
        case .none: return []
        case .cr:   return [0x0D]
        case .lf:   return [0x0A]
        case .crlf: return [0x0D, 0x0A]
        }
    }
}

// MARK: - Send Mode
enum SendMode: String, CaseIterable, Identifiable {
    case ascii = "ASCII", hex = "HEX"
    var id: String { rawValue }
}

// MARK: - Macro
struct Macro: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var command: String
    var mode: String = "ASCII"
    
    static func == (lhs: Macro, rhs: Macro) -> Bool {
            return lhs.id == rhs.id &&
                   lhs.name == rhs.name &&
                   lhs.command == rhs.command &&
                   lhs.mode == rhs.mode
        }
}

// MARK: - Serial Config
struct SerialConfig {
    var port: String = ""
    var baudRate: BaudRate = .b115200
    var dataBits: DataBits = .eight
    var stopBits: StopBits = .one
    var parity: Parity = .none
    var flowControl: FlowControl = .none
}

// MARK: - Statistics
struct SerialStats {
    var rxBytes: Int = 0
    var txBytes: Int = 0
    var rxPackets: Int = 0
    var txPackets: Int = 0
    var errors: Int = 0
    var connectedSince: Date?

    var uptime: String {
        guard let start = connectedSince else { return "—" }
        let s = Int(Date().timeIntervalSince(start))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s/60)m \(s%60)s" }
        return "\(s/3600)h \(s%3600/60)m"
    }
}
