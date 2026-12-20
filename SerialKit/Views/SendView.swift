import SwiftUI
import Combine
import AppKit

struct SendView: View {
    @ObservedObject var serial: SerialPortManager
    @State private var inputText = ""
    @State private var sendMode: SendMode = .ascii
    @State private var eolMode: EOLMode = .crlf
    @State private var repeatEnabled = false
    @State private var repeatInterval: Double = 1000
    @State private var repeatTimer: Timer?
    @State private var history: [HistoryEntry] = []
    @State private var isSending = false

    struct HistoryEntry: Identifiable {
        let id = UUID()
        let text: String
        let mode: SendMode
        let timestamp: Date

        var timeString: String {
            let f = DateFormatter()
            f.dateFormat = "HH:mm:ss"
            return f.string(from: timestamp)
        }
    }

    var body: some View {
        HSplitView {
            // Left: composer
            VStack(spacing: 0) {
                // Header
                HStack {
                    Label("Send Data", systemImage: "paperplane.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    ConnectionRequiredBadge(isConnected: serial.isConnected)
                }
                .padding(16)
                .background(.bar)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {

                        // Mode selector
                        CardSection(title: "Send Mode") {
                            HStack(spacing: 0) {
                                ForEach(SendMode.allCases) { m in
                                    ModeTab(
                                        label: m.rawValue,
                                        icon: m == .ascii ? "textformat" : "00.square",
                                        isSelected: sendMode == m
                                    ) {
                                        sendMode = m
                                        inputText = ""
                                    }
                                }
                            }
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                            .padding(2)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator, lineWidth: 0.5))
                        }

                        // Input area
                        CardSection(title: sendMode == .ascii ? "Message" : "HEX Bytes") {
                            VStack(alignment: .leading, spacing: 8) {
                                TextEditor(text: $inputText)
                                    .font(.system(size: 14, design: .monospaced))
                                    .frame(minHeight: 120)
                                    .scrollContentBackground(.hidden)
                                    .padding(10)
                                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator, lineWidth: 0.5))

                                if sendMode == .ascii {
                                    HStack {
                                        Text("Byte count: \(inputText.utf8.count)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text("Ctrl+Return to send")
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                    }
                                } else {
                                    Text("Format: space-separated hex bytes, e.g. 41 54 2B 47 4D 52 0D 0A")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        // EOL (ASCII only)
                        if sendMode == .ascii {
                            CardSection(title: "End of Line") {
                                HStack(spacing: 6) {
                                    ForEach(EOLMode.allCases) { eol in
                                        EOLChip(label: eol.rawValue, isSelected: eolMode == eol) {
                                            eolMode = eol
                                        }
                                    }
                                    Spacer()
                                }
                            }
                        }

                        // Repeat
                        CardSection(title: "Repeat") {
                            VStack(spacing: 10) {
                                HStack {
                                    Toggle("Send repeatedly", isOn: $repeatEnabled)
                                        .onChange(of: repeatEnabled) { on in
                                            if on { startRepeat() } else { stopRepeat() }
                                        }
                                    Spacer()
                                    if repeatEnabled {
                                        Text("Active")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(.green.opacity(0.1), in: Capsule())
                                    }
                                }

                                if repeatEnabled {
                                    HStack(spacing: 10) {
                                        Text("Interval:")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.secondary)
                                        Slider(value: $repeatInterval, in: 100...10000, step: 100)
                                            .onChange(of: repeatInterval) { _ in
                                                if repeatEnabled { restartRepeat() }
                                            }
                                        Text("\(Int(repeatInterval)) ms")
                                            .font(.system(size: 13, design: .monospaced))
                                            .frame(width: 70)
                                    }
                                }
                            }
                        }

                        // Send button
                        Button {
                            doSend()
                        } label: {
                            HStack {
                                if isSending {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "paperplane.fill")
                                }
                                Text("Send")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!serial.isConnected || inputText.trimmingCharacters(in: .whitespaces).isEmpty)
                        .keyboardShortcut(.return, modifiers: [.command])
                    }
                    .padding(16)
                }
            }
            .frame(minWidth: 380)

            // Right: history
            VStack(spacing: 0) {
                HStack {
                    Label("History", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if !history.isEmpty {
                        Button("Clear") { history.removeAll() }
                            .buttonStyle(.borderless)
                            .font(.system(size: 12))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.bar)

                Divider()

                if history.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock")
                            .font(.system(size: 32, weight: .thin))
                            .foregroundStyle(.quaternary)
                        Text("No history yet")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 13))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(history.reversed()) { entry in
                            HistoryRow(entry: entry) {
                                inputText = entry.text
                                sendMode = entry.mode
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .frame(minWidth: 220, maxWidth: 320)
        }
    }

    // MARK: - Actions
    func doSend() {
        let trimmed = inputText.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, serial.isConnected else { return }

        if sendMode == .ascii {
            serial.send(text: trimmed, eol: eolMode)
        } else {
            serial.sendHex(trimmed)
        }

        history.append(HistoryEntry(text: trimmed, mode: sendMode, timestamp: Date()))
        if history.count > 100 { history.removeFirst() }
    }

    func startRepeat() {
        stopRepeat()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: repeatInterval / 1000, repeats: true) { _ in
            if serial.isConnected { doSend() }
        }
    }

    func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    func restartRepeat() {
        if repeatEnabled { startRepeat() }
    }
}

// MARK: - Card Section
struct CardSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.8)
            content
        }
    }
}

// MARK: - Mode Tab
struct ModeTab: View {
    let label: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12))
                Text(label).font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(isSelected ? Color(nsColor: .controlBackgroundColor) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(isSelected ? .primary : .secondary)
        }
        .buttonStyle(.plain)
        .padding(2)
    }
}

// MARK: - EOL Chip
struct EOLChip: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action, label: {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(isSelected ? Color.accentColor.opacity(0.1) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(
                            isSelected
                            ? Color.accentColor.opacity(0.4)
                            : Color(NSColor.separatorColor),
                            lineWidth: 0.5
                        )
                )
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
        })
        .buttonStyle(.plain)
    }
}

// MARK: - Connection Required Badge
struct ConnectionRequiredBadge: View {
    let isConnected: Bool

    var body: some View {
        if !isConnected {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                Text("Not connected")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.orange)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.orange.opacity(0.1), in: Capsule())
        }
    }
}

// MARK: - History Row
struct HistoryRow: View {
    let entry: SendView.HistoryEntry
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: entry.mode == .ascii ? "text.alignleft" : "00.square")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.text)
                        .font(.system(size: 12, design: .monospaced))
                        .lineLimit(2)
                        .truncationMode(.tail)
                    Text(entry.timeString)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }

                Spacer()

                Image(systemName: "arrow.up.left")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .opacity(isHovered ? 1 : 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isHovered ? Color.primary.opacity(0.05) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
