import SwiftUI

struct DeviceHistorySettings: View {
    let preferences: Preferences
    @Environment(\.dismiss) private var dismiss
    @State private var age = 90
    @State private var removal: Removal?
    @State private var reset = false

    private struct Removal {
        let days: Int
        let entries: Set<DeviceKey>
        let changeRetention: Bool
    }

    private var controllers: [AudioController] { [preferences.audio, preferences.camera] }

    private func candidates(_ days: Int) -> Set<DeviceKey> {
        controllers.reduce(into: Set<DeviceKey>()) { entries, controller in
            entries.formUnion(controller.cleanupCandidates(olderThan: days))
        }
    }

    private var retention: Binding<Int> {
        Binding(
            get: { preferences.audio.historyRetentionDays },
            set: { days in
                let expired = days == 0 ? [] : candidates(days)
                let change = Removal(days: days, entries: expired, changeRetention: true)
                if !expired.isEmpty && preferences.confirmations[.reduceDevices] {
                    removal = change
                } else {
                    apply(change)
                }
            })
    }

    private func apply(_ change: Removal) {
        for controller in controllers {
            if !change.entries.isEmpty {
                controller.clearHistory(olderThan: change.days, matching: change.entries)
            }
            if change.changeRetention { controller.historyRetentionDays = change.days }
        }
    }

    private func resetDevices() {
        for controller in controllers { controller.resetDevices() }
        dismiss()
    }

    private struct Preview: Identifiable {
        let id: DeviceKey
        let name: String
        let date: Date?
    }

    private var preview: [Preview] {
        (AudioDirection.audio + [.camera]).flatMap { direction -> [Preview] in
            let controller = direction == .camera ? preferences.camera : preferences.audio
            return controller.offlineDevices(direction, olderThan: age).map { device in
                Preview(
                    id: DeviceKey(direction: direction, id: device.id), name: device.name,
                    date: controller.lastSeen(device.id, for: direction))
            }
        }
    }

    var body: some View {
        let items = preview
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("Device History")).font(.settingsTitle)
                    .accessibilityAddTraits(.isHeader)
                Text(tr("Cleanup skips pinned and connected devices in all three lists."))
                    .font(.settingsNote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 11) {
                GridRow {
                    Text(tr("Auto-cleanup")).frame(maxWidth: .infinity, alignment: .leading)
                    Picker(tr("Auto-cleanup"), selection: retention) {
                        ForEach(DeviceHistory.periods, id: \.self) { days in
                            Text(tr("After %@ days", String(days))).tag(days)
                        }
                        Text(tr("No time limit")).tag(0)
                    }
                }
                GridRow {
                    Text(tr("Clear History")).frame(maxWidth: .infinity, alignment: .leading)
                    Picker(tr("Last seen"), selection: $age) {
                        ForEach(DeviceHistory.periods, id: \.self) { days in
                            Text(tr("Over %@ days ago", String(days))).tag(days)
                        }
                        Text(tr("Any time")).tag(0)
                    }
                }
            }
            .labelsHidden()
            .buttonBorderShape(.capsule)
            .controlSize(.regular)
            if items.isEmpty {
                Label(tr("Nothing to clear for this period."), systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 30)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            HStack(spacing: 8) {
                                Text(item.name).fixedSize(horizontal: false, vertical: true).help(item.name)
                                Spacer(minLength: 4)
                                Text(item.id.direction.title)
                                    .foregroundStyle(.secondary)
                                if let date = item.date {
                                    Text(
                                        date.formatted(.dateTime.year().month().day().locale(AirL10n.locale))
                                    )
                                    .monospacedDigit()
                                    .frame(minWidth: 112, alignment: .trailing)
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 27)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .frame(maxHeight: 132)
                .fixedSize(horizontal: false, vertical: true)
                .scrollBounceBehavior(.basedOnSize)
                .padding(.vertical, 5)
                .background(.primary.opacity(0.04), in: .rect(cornerRadius: 10))
            }
            Divider()
            HStack(spacing: 8) {
                let confirmReset = preferences.confirmations[.resetDevices]
                Button(
                    confirmationTitle(tr("Reset Device Preferences…"), required: confirmReset),
                    role: confirmReset ? nil : .destructive
                ) {
                    if confirmReset { reset = true } else { resetDevices() }
                }
                Spacer()
                if !items.isEmpty {
                    let confirmClear = preferences.confirmations[.clearDevices]
                    Button(
                        confirmationTitle(tr("Clear (%@)…", String(items.count)), required: confirmClear),
                        role: confirmClear ? nil : .destructive
                    ) {
                        let change = Removal(days: age, entries: Set(items.map(\.id)), changeRetention: false)
                        if confirmClear { removal = change } else { apply(change) }
                    }
                }
                Button(tr("Done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .buttonBorderShape(.capsule)
            .controlSize(.regular)
        }
        .font(.settingsLabel)
        .padding(20)
        .frame(width: 528)
        .modifier(SettingsSurface(theme: preferences.glass.theme))
        .fixedSize(horizontal: false, vertical: true)
        .onExitCommand { dismiss() }
        .alert(
            removal?.entries.count == 1
                ? tr("Remove one offline entry?")
                : tr("Remove %@ offline entries?", String(removal?.entries.count ?? 0)),
            isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
            presenting: removal
        ) { change in
            Button(change.changeRetention ? tr("Save and Clear") : tr("Clear History"), role: .destructive) {
                apply(change)
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { change in
            if change.changeRetention {
                Text(
                    tr(
                        "Air will clear these entries now and automatically remove unpinned devices after %@ days offline. This applies to input, output, and camera.",
                        String(change.days)))
            } else {
                Text(
                    tr(
                        "This removes matching entries for input, output, and camera. Pinned devices and Bluetooth pairings stay the same."
                    ))
            }
        }
        .alert(tr("Reset device preferences?"), isPresented: $reset) {
            Button(tr("Reset Devices"), role: .destructive) { resetDevices() }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(
                tr(
                    "Clear all three priority lists and device history, and restore 180-day cleanup. macOS will choose the defaults. Connected devices and Bluetooth pairings stay available."
                ))
        }
    }
}
