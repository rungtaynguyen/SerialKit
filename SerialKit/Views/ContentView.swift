import SwiftUI

struct ContentView: View {
    @StateObject private var serial = SerialPortManager()
    @State private var selectedTab: AppTab = .monitor

    var body: some View {
        NavigationSplitView {
            SidebarView(serial: serial, selectedTab: $selectedTab)
                .frame(minWidth: 240, maxWidth: 280)
        } detail: {
            Group {
                switch selectedTab {
                    case .monitor:  MonitorView(serial: serial)
                    case .ports:    PortScannerView(serial: serial)
                    case .stats:    StatsView(serial: serial)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                ConnectionBadge(serial: serial)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: { serial.clearMessages() }) {
                    Label("Clear", systemImage: "trash")
                }
                .help("Clear all messages")

                Button(action: exportLog) {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Export log to file")
            }
        }
        .onAppear {
            serial.scanPorts()
        }
    }

    func exportLog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "serialkit-log-\(Int(Date().timeIntervalSince1970)).txt"
        panel.allowedContentTypes = [.plainText]
        panel.begin { response in
            if response == .OK, let url = panel.url {
                try? serial.exportLog().write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }
}

// MARK: - App Tab
enum AppTab: String, CaseIterable {
    case monitor = "Monitor"
    case ports = "Port Scanner"
    case stats = "Statistics"

    var icon: String {
        switch self {
        case .monitor: return "waveform"
        case .ports:   return "cable.connector"
        case .stats:   return "chart.bar"
        }
    }
}
// MARK: - Connection Badge
struct ConnectionBadge: View {
    @ObservedObject var serial: SerialPortManager

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(badgeColor)
                .frame(width: 8, height: 8)
                .shadow(color: badgeColor.opacity(0.6), radius: 3)

            Text(badgeLabel)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(.separator, lineWidth: 0.5))
    }

    var badgeColor: Color {
        if serial.isConnecting { return .yellow }
        if serial.isConnected  { return .green  }
        return .secondary
    }

    var badgeLabel: String {
        if serial.isConnecting { return "Connecting…" }
        if serial.isConnected  {
            return "\(serial.config.port.components(separatedBy: "/").last ?? serial.config.port) · \(serial.config.baudRate.label)"
        }
        return "Disconnected"
    }
}
