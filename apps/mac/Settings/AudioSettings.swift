import SwiftUI

struct AudioSettings: View {
    let audio: AudioController

    var body: some View {
        Form {
            // AudioController publishes both user actions and automatic routing errors here.
            if let message = audio.errorMessage {
                LabeledContent {
                    Button("Refresh") { audio.refresh() }
                } label: {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            devices(.input, title: "Input")
            devices(.output, title: "Output")
        }
    }

    @ViewBuilder
    private func devices(_ direction: AudioDirection, title: String) -> some View {
        let devices = audio.devices(direction)
        let pinned = devices.filter { $0.priority != nil }
        let activePin = pinned.first { $0.isConnected }
        Section {
            if devices.isEmpty {
                Text("No devices connected").foregroundStyle(.secondary)
            }
            ForEach(devices) { device in
                HStack(spacing: 10) {
                    Button {
                        try? audio.select(device.id, for: direction)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: device.symbol)
                                .frame(width: 22)
                                .foregroundStyle(.secondary)
                            Text(device.name).lineLimit(2).multilineTextAlignment(.leading)
                            if device.isCurrent {
                                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                            } else if !device.isConnected {
                                Text("Offline").font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!device.isConnected)
                    .accessibilityLabel(device.name)
                    .accessibilityValue(device.isCurrent ? "Current" : device.isConnected ? "" : "Offline")
                    .help(
                        activePin != nil && activePin?.id != device.id
                            ? "Use and pin \(device.name) first" : "Use \(device.name)")

                    if let priority = device.priority {
                        if pinned.count > 1 {
                            Text("\(priority)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Priority \(priority)")
                            Button("Move \(device.name) up", systemImage: "chevron.up") {
                                try? audio.movePinned(device.id, to: priority - 2, for: direction)
                            }
                            .disabled(priority <= 1)
                            .help("Increase priority")
                            Button("Move \(device.name) down", systemImage: "chevron.down") {
                                try? audio.movePinned(device.id, to: priority, for: direction)
                            }
                            .disabled(priority >= pinned.count)
                            .help("Decrease priority")
                        }
                        Button("Unpin \(device.name)", systemImage: "pin.fill") {
                            try? audio.setPinned(false, id: device.id, for: direction)
                        }
                        .foregroundStyle(.tint)
                        .help("Unpin \(device.name)")
                    } else {
                        Button("Pin \(device.name)", systemImage: "pin") {
                            try? audio.setPinned(true, id: device.id, for: direction)
                        }
                        .foregroundStyle(.secondary)
                        .help(
                            pinned.isEmpty
                                ? "Always use \(device.name) when connected"
                                : "Add \(device.name) as a fallback")
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .controlSize(.regular)
                .frame(minHeight: 22)
            }
        } header: {
            Text(title)
        } footer: {
            if direction == .input {
                Text(
                    "Pin your microphone to keep using it when headphones connect. Air uses the first available pinned device in each list."
                )
            } else {
                Text("Air controls the Mac’s default devices. Apps can choose their own devices.")
            }
            if activePin != nil {
                Text(
                    "Use the pin to add a fallback. Select a different \(direction.rawValue) to make it the first pin."
                )
            }
        }
    }
}
