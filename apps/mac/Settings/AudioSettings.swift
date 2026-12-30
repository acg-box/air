import SwiftUI

struct AudioSettings: View {
    let preferences: Preferences
    private var audio: AudioController { preferences.audio }

    var body: some View {
        Form {
            // The controller publishes both failed user actions and automatic routing errors.
            if let message = audio.errorMessage {
                SettingsActionRow {
                    Button("Refresh") { audio.refresh() }
                } label: {
                    Label {
                        Text(message)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            }
            devices(.input, title: "Input")
            devices(.output, title: "Output")
            let actions = preferences.actions.filter { ["in", "out", "audio"].contains($0.id) }
            Section("Shortcuts") {
                ForEach(actions) { action in
                    ShortcutRow(preferences: preferences, action: action)
                }
            }
            Section("Keywords") {
                ForEach(actions) { action in
                    KeywordRow(preferences: preferences, action: action)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func devices(_ direction: AudioDirection, title: String) -> some View {
        let devices = audio.devices(direction)
        let pinned = devices.filter { $0.priority != nil }
        let preferred = pinned.first(where: \.isConnected)
        return Section {
            if devices.isEmpty {
                Text("No devices connected").foregroundStyle(.secondary)
            }
            ForEach(devices) { device in
                let pin = device.pinAction(in: devices)
                let promote = device.isConnected && preferred != nil && preferred?.id != device.id
                HStack(spacing: 10) {
                    selection(device, for: direction, promote: promote, pinCount: pinned.count)

                    Button(pin.title, systemImage: device.priority == nil ? "pin" : "pin.slash") {
                        try? audio.setPinned(device.priority == nil, id: device.id, for: direction)
                    }
                    .fixedSize()
                    .accessibilityLabel(pin.help)
                    .help(pin.help)

                    if let priority = device.priority, pinned.count > 1 {
                        ControlGroup {
                            Button("Move \(device.name) up", systemImage: "chevron.up") {
                                try? audio.movePinned(device.id, to: priority - 2, for: direction)
                            }
                            .disabled(priority == 1)
                            .help("Increase priority")
                            Button("Move \(device.name) down", systemImage: "chevron.down") {
                                try? audio.movePinned(device.id, to: priority, for: direction)
                            }
                            .disabled(priority == pinned.count)
                            .help("Decrease priority")
                        }
                        .labelStyle(.iconOnly)
                        .fixedSize()
                    }
                }
                .controlSize(.small)
            }
        } header: {
            Text(title)
        } footer: {
            if direction == .input && !devices.isEmpty && pinned.isEmpty {
                Text("Select a microphone to use it now. Pin it to keep using it when headphones connect.")
            } else if direction == .output {
                Text(
                    "Air uses the first connected pin in each list as your Mac’s default. Apps can choose other devices."
                )
            }
        }
    }

    private func selection(
        _ device: AudioDevice, for direction: AudioDirection, promote: Bool, pinCount: Int
    ) -> some View {
        let help =
            promote ? "Use \(device.name) and pin it first" : "Use \(device.name) for \(direction.rawValue)"
        let state = !device.isConnected ? "Offline" : device.isCurrent ? "Default" : nil
        let pin = device.priority.map { pinCount > 1 ? "Priority \($0)" : "Pinned" }
        let status = [state, pin].compactMap { $0 }.joined(separator: " · ")

        return Button {
            try? audio.select(device.id, for: direction)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: device.symbol)
                    .font(.title3)
                    .foregroundStyle(device.isCurrent ? Color.accentColor : .secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                        .font(.body.weight(device.isCurrent ? .medium : .regular))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !status.isEmpty || promote {
                        HStack(spacing: 6) {
                            if device.isCurrent {
                                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                            }
                            if !status.isEmpty {
                                Text(status).foregroundStyle(.secondary)
                            }
                            if promote {
                                Text("Use & Pin First").foregroundStyle(.tint)
                            }
                        }
                        .font(.callout)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!device.isConnected)
        .accessibilityLabel(device.name)
        .accessibilityValue(status)
        .accessibilityHint(device.isConnected ? help : "")
        .help(device.isConnected ? help : "\(device.name) is offline")
    }
}
