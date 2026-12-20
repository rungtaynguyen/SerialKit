import SwiftUI

// MARK: - Port Scanner View
struct PortScannerView: View {
    @ObservedObject var serial: SerialPortManager
    @State private var isScanning = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Port Scanner", systemImage: "cable.connector")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button {
                    isScanning = true
                    serial.scanPorts()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { isScanning = false }
                } label: {
                    HStack(spacing: 5) {
                        if isScanning {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text("Scan")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(16)
            .background(.bar)

            Divider()

            if serial.availablePorts.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "cable.connector.slash")
                        .font(.system(size: 40, weight: .thin))
                        .foregroundStyle(.quaternary)
                    Text("No serial ports found")
                        .foregroundStyle(.secondary)
                    Text("Connect a USB-Serial adapter and click Scan")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(serial.availablePorts) { port in
                    PortRow(port: port)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }
}

struct PortRow: View {
    let port: PortInfo

    var chipsetColor: Color {
        if port.description.contains("Silicon Labs") || port.description.contains("CP210") { return .blue }
        if port.description.contains("FTDI") { return .orange }
        if port.description.contains("WCH") || port.description.contains("CH340") { return .purple }
        if port.description.contains("Arduino") { return .teal }
        return .secondary
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: port.isUSB ? "cable.connector" : "cable.connector.horizontal")
                .font(.system(size: 20, weight: .thin))
                .foregroundStyle(chipsetColor)
                .frame(width: 36, height: 36)
                .background(chipsetColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text(port.path)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                Text(port.description)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                if !port.vendorID.isEmpty {
                    Text("VID:\(port.vendorID)  PID:\(port.productID)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Circle()
                    .fill(.green)
                    .frame(width: 8, height: 8)
                    .shadow(color: .green, radius: 2)
                Text("Available")
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - Stats View
struct StatsView: View {
    @ObservedObject var serial: SerialPortManager
    @State private var timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    @State private var tick = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Statistics", systemImage: "chart.bar.fill")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("Reset") { serial.stats = SerialStats(); serial.stats.connectedSince = serial.isConnected ? Date() : nil }
                    .buttonStyle(.borderless)
            }
            .padding(16)
            .background(.bar)

            Divider()

            ScrollView {
                VStack(spacing: 20) {
                    // Big stats
                    LazyVGrid(columns: Array(repeating: .init(.flexible()), count: 2), spacing: 12) {
                        BigStatCard(
                            value: formatBytes(serial.stats.rxBytes),
                            label: "Received",
                            icon: "arrow.down.circle.fill",
                            color: .blue
                        )
                        BigStatCard(
                            value: formatBytes(serial.stats.txBytes),
                            label: "Transmitted",
                            icon: "arrow.up.circle.fill",
                            color: .green
                        )
                        BigStatCard(
                            value: "\(serial.stats.rxPackets)",
                            label: "RX Packets",
                            icon: "tray.and.arrow.down",
                            color: .cyan
                        )
                        BigStatCard(
                            value: "\(serial.stats.txPackets)",
                            label: "TX Packets",
                            icon: "tray.and.arrow.up",
                            color: .teal
                        )
                    }

                    // Session info
                    GroupBox("Session") {
                        VStack(spacing: 8) {
                            StatRow(label: "Status", value: serial.isConnected ? "Connected" : "Disconnected",
                                    valueColor: serial.isConnected ? .green : .secondary)
                            StatRow(label: "Port", value: serial.config.port.isEmpty ? "—" : serial.config.port)
                            StatRow(label: "Baud Rate", value: serial.isConnected ? "\(serial.config.baudRate.rawValue)" : "—")
                            StatRow(label: "Uptime", value: serial.stats.uptime)
                            StatRow(label: "Messages", value: "\(serial.messages.count)")
                            StatRow(label: "Errors", value: "\(serial.stats.errors)",
                                    valueColor: serial.stats.errors > 0 ? .red : .primary)
                        }
                        .padding(4)
                    }
                    .groupBoxStyle(.automatic)

                    // Signal state
                    GroupBox("Signal Lines") {
                        VStack(spacing: 8) {
                            SignalStatRow(label: "DTR (Output)", isHigh: serial.dtr, enabled: serial.isConnected)
                            SignalStatRow(label: "RTS (Output)", isHigh: serial.rts, enabled: serial.isConnected)
                            SignalStatRow(label: "CTS (Input)",  isHigh: serial.cts, enabled: serial.isConnected)
                            SignalStatRow(label: "DSR (Input)",  isHigh: serial.dsr, enabled: serial.isConnected)
                        }
                        .padding(4)
                    }
                }
                .padding(16)
            }
        }
        .onReceive(timer) { _ in tick += 1 } // force redraw for uptime
    }

    func formatBytes(_ n: Int) -> String {
        if n < 1024 { return "\(n) B" }
        if n < 1024*1024 { return String(format: "%.1f KB", Double(n)/1024) }
        return String(format: "%.2f MB", Double(n)/1024/1024)
    }
}

struct BigStatCard: View {
    let value: String
    let label: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Spacer()
            }
            Text(value)
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.15), lineWidth: 0.5))
    }
}

struct StatRow: View {
    let label: String
    let value: String
    var valueColor: Color = .primary

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(valueColor)
        }
    }
}

struct SignalStatRow: View {
    let label: String
    let isHigh: Bool
    let enabled: Bool

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Spacer()
            HStack(spacing: 5) {
                Circle()
                    .fill(enabled ? (isHigh ? Color.green : Color.red) : Color.secondary.opacity(0.3))
                    .frame(width: 8, height: 8)
                Text(enabled ? (isHigh ? "HIGH" : "LOW") : "—")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(enabled ? (isHigh ? .green : .red) : .secondary)
            }
        }
    }
}
