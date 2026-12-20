import SwiftUI

struct SidebarView: View {
    @ObservedObject var serial: SerialPortManager
    @Binding var selectedTab: AppTab

    @State private var selectedPort: PortInfo?
    @State private var baudRate: BaudRate = .b115200
    @State private var dataBits: DataBits = .eight
    @State private var stopBits: StopBits = .one
    @State private var parity: Parity = .none
    @State private var flowControl: FlowControl = .none
    @State private var showAdvanced = false

    var body: some View {
        VStack(spacing: 0) {
            // App header
            HStack(spacing: 10) {
                Image(systemName: "cable.connector.horizontal")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.blue)
                Text("SerialKit")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(.ultraThinMaterial)

            Divider()

            ScrollView {
                VStack(spacing: 0) {
                    // Navigation
                    SidebarSection(title: "View") {
                        ForEach(AppTab.allCases, id: \.self) { tab in
                            NavRow(
                                icon: tab.icon,
                                label: tab.rawValue,
                                isSelected: selectedTab == tab
                            ) {
                                selectedTab = tab
                            }
                        }
                    }

                    Divider().padding(.vertical, 4)

                    // Port selection
                    SidebarSection(title: "Port") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Picker("", selection: $selectedPort) {
                                    Text("Select port…").tag(Optional<PortInfo>.none)
                                    ForEach(serial.availablePorts) { port in
                                        Text(port.path.components(separatedBy: "/").last ?? port.path)
                                            .tag(Optional(port))
                                    }
                                }
                                .labelsHidden()

                                Button {
                                    serial.scanPorts()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 12))
                                }
                                .buttonStyle(.borderless)
                                .help("Refresh port list")
                            }

                            if let port = selectedPort {
                                Text(port.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    // Baud rate
                    SidebarSection(title: "Baud Rate") {
                        VStack(spacing: 6) {
                            Picker("", selection: $baudRate) {
                                ForEach(BaudRate.allCases) { b in
                                    Text("\(b.rawValue)").tag(b)
                                }
                            }
                            .labelsHidden()

                            // Quick select grid
                            LazyVGrid(columns: Array(repeating: .init(.flexible()), count: 3), spacing: 4) {
                                ForEach([BaudRate.b9600, .b115200, .b921600], id: \.self) { b in
                                    Button(b.label) { baudRate = b }
                                        .buttonStyle(QuickBaudButtonStyle(isSelected: baudRate == b))
                                }
                            }
                        }
                    }

                    // Advanced config
                    SidebarSection(title: nil) {
                        DisclosureGroup("Advanced Settings", isExpanded: $showAdvanced) {
                            VStack(spacing: 8) {
                                LabeledRow(label: "Data Bits") {
                                    Picker("", selection: $dataBits) {
                                        ForEach(DataBits.allCases) { d in
                                            Text(d.label).tag(d)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 70)
                                }

                                LabeledRow(label: "Stop Bits") {
                                    Picker("", selection: $stopBits) {
                                        ForEach(StopBits.allCases) { s in
                                            Text(s.rawValue).tag(s)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 70)
                                }

                                LabeledRow(label: "Parity") {
                                    Picker("", selection: $parity) {
                                        ForEach(Parity.allCases) { p in
                                            Text(p.rawValue).tag(p)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 80)
                                }

                                LabeledRow(label: "Flow Ctrl") {
                                    Picker("", selection: $flowControl) {
                                        ForEach(FlowControl.allCases) { f in
                                            Text(f.rawValue).tag(f)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 90)
                                }
                            }
                            .padding(.top, 8)
                        }
                        .font(.system(size: 12))
                    }

                    // Connect button
                    SidebarSection(title: nil) {
                        if serial.isConnected {
                            Button {
                                serial.disconnect()
                            } label: {
                                Label("Disconnect", systemImage: "minus.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            .controlSize(.regular)
                        } else {
                            Button {
                                guard let port = selectedPort else { return }
                                var cfg = SerialConfig()
                                cfg.port = port.path
                                cfg.baudRate = baudRate
                                cfg.dataBits = dataBits
                                cfg.stopBits = stopBits
                                cfg.parity = parity
                                cfg.flowControl = flowControl
                                serial.connect(config: cfg)
                            } label: {
                                if serial.isConnecting {
                                    Label("Connecting…", systemImage: "circle.dotted")
                                        .frame(maxWidth: .infinity)
                                } else {
                                    Label("Connect", systemImage: "plus.circle.fill")
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.blue)
                            .controlSize(.regular)
                            .disabled(selectedPort == nil || serial.isConnecting)
                        }

                        if let err = serial.connectionError {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                        }
                    }

                    Divider().padding(.vertical, 4)

                    // Signal lines
                    SidebarSection(title: "Signal Lines") {
                        VStack(spacing: 8) {
                            SignalToggleRow(
                                label: "DTR",
                                isOn: Binding(
                                    get: { serial.dtr },
                                    set: { serial.setDTR($0) }
                                ),
                                isOutput: true,
                                enabled: serial.isConnected
                            )
                            SignalToggleRow(
                                label: "RTS",
                                isOn: Binding(
                                    get: { serial.rts },
                                    set: { serial.setRTS($0) }
                                ),
                                isOutput: true,
                                enabled: serial.isConnected
                            )
                            Divider()
                            SignalReadRow(label: "CTS", isHigh: serial.cts, enabled: serial.isConnected)
                            SignalReadRow(label: "DSR", isHigh: serial.dsr, enabled: serial.isConnected)
                        }
                    }
                }
                .padding(.bottom, 12)
            }
        }
        .background(.ultraThinMaterial)
    }
}

// MARK: - Subcomponents

struct SidebarSection<Content: View>: View {
    let title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title.uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(1)
            }
            content
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

struct NavRow: View {
    let icon: String
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .frame(width: 20)
                    .foregroundStyle(isSelected ? .white : .secondary)
                Text(label)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .white : .primary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isSelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct LabeledRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Spacer()
            content
        }
    }
}

struct SignalToggleRow: View {
    let label: String
    @Binding var isOn: Bool
    let isOutput: Bool
    let enabled: Bool

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .frame(width: 36, alignment: .leading)
            Text("OUTPUT")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.5)
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(!enabled)
        }
    }
}

struct SignalReadRow: View {
    let label: String
    let isHigh: Bool
    let enabled: Bool

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .frame(width: 36, alignment: .leading)
            Text("INPUT")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.5)
            Spacer()
            HStack(spacing: 4) {
                Circle()
                    .fill(enabled ? (isHigh ? .green : .red) : .secondary.opacity(0.4))
                    .frame(width: 8, height: 8)
                Text(enabled ? (isHigh ? "HIGH" : "LOW") : "—")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(enabled ? (isHigh ? .green : .red) : .secondary)
            }
        }
    }
}

struct QuickBaudButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(
                isSelected ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1),
                in: RoundedRectangle(cornerRadius: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(isSelected ? Color.accentColor.opacity(0.5) : Color.clear, lineWidth: 1)
            )
            .foregroundColor(isSelected ? .accentColor : .primary)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
