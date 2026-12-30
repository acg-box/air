import SwiftUI

struct AudioSettings: View {
    let preferences: Preferences
    private var audio: AudioController { preferences.audio }

    var body: some View {
        Form {
            // The controller publishes both failed user actions and automatic routing errors.
            if let message = audio.errorMessage {
                SettingsActionRow {
                    Button(tr("Refresh")) { audio.refresh() }
                } label: {
                    Label {
                        Text(message)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            }
            devices(.input, title: tr("Input"))
            devices(.output, title: tr("Output"))
            let actions = preferences.actions.filter { ["in", "out", "audio"].contains($0.id) }
            Section(tr("Shortcuts")) {
                ForEach(actions) { action in
                    ShortcutRow(preferences: preferences, action: action)
                }
            }
            Section(tr("Keywords")) {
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
                Text(tr("No devices connected")).foregroundStyle(.secondary)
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
                            Button(tr("Move %@ up", device.name), systemImage: "chevron.up") {
                                try? audio.movePinned(device.id, to: priority - 2, for: direction)
                            }
                            .disabled(priority == 1)
                            .help(tr("Increase priority"))
                            Button(tr("Move %@ down", device.name), systemImage: "chevron.down") {
                                try? audio.movePinned(device.id, to: priority, for: direction)
                            }
                            .disabled(priority == pinned.count)
                            .help(tr("Decrease priority"))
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
                Text(
                    tr("Select a microphone to use it now. Pin it to keep using it when headphones connect."))
            } else if direction == .output {
                Text(
                    tr(
                        "Air uses the first connected pin in each list as your Mac’s default. Apps can choose other devices."
                    )
                )
            }
        }
    }

    private func selection(
        _ device: AudioDevice, for direction: AudioDirection, promote: Bool, pinCount: Int
    ) -> some View {
        let help =
            if promote {
                tr("Use %@ and pin it first", device.name)
            } else if direction == .input {
                tr("Use %@ for input", device.name)
            } else {
                tr("Use %@ for output", device.name)
            }
        let state = !device.isConnected ? tr("Offline") : device.isCurrent ? tr("Default") : nil
        let pin = device.priority.map { pinCount > 1 ? tr("Priority %@", String($0)) : tr("Pinned") }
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
                                Text(tr("Use & Pin First")).foregroundStyle(.tint)
                            }
                        }
                        .font(.callout)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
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
        .help(device.isConnected ? help : tr("%@ is offline", device.name))
    }
}
