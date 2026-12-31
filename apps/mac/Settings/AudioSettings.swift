import SwiftUI
import UniformTypeIdentifiers

struct AudioSettings: View {
    @Environment(\.settingsTheme.accent) private var accent
    let preferences: Preferences
    let direction: AudioDirection
    @State private var orderID = UUID()
    @State private var dropTarget: String?
    @State private var showOffline = false
    @State private var manageHistory = false
    @State private var forgetting: AudioDevice?

    private var controller: AudioController {
        direction == .camera ? preferences.camera : preferences.audio
    }

    var body: some View {
        let devices = controller.devices(direction)
        let pinned = devices.filter { $0.priority != nil }
        let available = devices.filter { $0.priority == nil }
        SettingsPage {
            if let message = controller.errorMessage {
                SettingsActionRow {
                    Button(tr("Refresh")) { controller.refresh() }
                } label: {
                    Label(message, systemImage: "exclamationmark.triangle")
                }
            }
            Section {
                if pinned.isEmpty {
                    Text(tr("macOS chooses the default until you pin a device."))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(pinned) { device in
                    priorityRow(device, pinned: pinned)
                }
            } header: {
                Text(tr("Priority order"))
            } footer: {
                if direction == .camera {
                    Text(
                        tr(
                            "Air sets the default camera without starting video. Apps can choose a different camera."
                        ))
                } else if pinned.count > 1 {
                    Text(
                        tr(
                            "Drag to reorder. Air uses the first connected device. Apps can choose a different device."
                        ))
                } else if !pinned.isEmpty {
                    Text(
                        tr(
                            "Air uses the first connected pin in each list as your Mac’s default. Apps can choose other devices."
                        ))
                }
            }
            if !available.isEmpty || devices.isEmpty {
                Section(
                    available.contains { !$0.isConnected }
                        ? tr("Detected devices") : tr("Available devices")
                ) {
                    if available.isEmpty {
                        Text(tr("No devices connected")).foregroundStyle(.secondary)
                    }
                    ForEach(available) { device in
                        availableRow(device, pinned: pinned)
                    }
                }
            }
            historySection(pinned: pinned)
            if direction != .camera {
                CommandSection(preferences: preferences, ids: ["in", "out", "audio"])
            }
        }
        .id(direction)
        .onChange(of: pinned.map(\.id)) { invalidateDrag() }
        .onChange(of: direction) {
            showOffline = false
            invalidateDrag()
        }
        .sheet(isPresented: $manageHistory) {
            DeviceHistorySettings(preferences: preferences)
        }
        .alert(
            tr("Forget “%@”?", forgetting?.name ?? ""),
            isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }),
            presenting: forgetting
        ) { device in
            Button(tr("Forget Device"), role: .destructive) { controller.forget(device.id, for: direction) }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { _ in
            Text(
                tr(
                    "Air will forget this offline device in %@. It can appear again when it reconnects. Bluetooth pairing stays the same.",
                    direction.title))
        }
    }

    private func historySection(pinned: [AudioDevice]) -> some View {
        let offline = controller.offlineDevices(direction)
        return Section {
            HStack(spacing: 8) {
                if offline.isEmpty {
                    SettingsIconLabel(tr("Device History"), "clock.arrow.circlepath")
                    Spacer()
                } else {
                    Button {
                        withAnimation(LauncherMotion.allowed ? .easeOut(duration: 0.14) : nil) {
                            showOffline.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(showOffline ? 90 : 0))
                                .frame(width: 18)
                                .accessibilityHidden(true)
                            Text(tr("Unpinned offline devices (%@)", String(offline.count)))
                        }
                        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showOffline ? tr("Expanded") : tr("Collapsed"))
                }
                Button(tr("Manage…")) { manageHistory = true }
                    .fixedSize()
                    .accessibilityLabel(tr("Manage Device History…"))
                    .help(tr("Manage Device History…"))
            }
            if showOffline {
                let confirmForget = preferences.confirmations[.forgetDevice]
                ForEach(offline) { device in
                    deviceRow(device) {
                        let pin = device.pinAction(in: pinned)
                        Button(pin.title, systemImage: "pin") {
                            try? controller.setPinned(true, id: device.id, for: direction)
                        }
                        .fixedSize()
                        .accessibilityLabel(tr("%@ · %@", pin.title, device.name))
                        .help(pin.help)
                        Button(
                            tr("Forget %@", device.name), systemImage: "trash",
                            role: confirmForget ? nil : .destructive
                        ) {
                            if confirmForget {
                                forgetting = device
                            } else {
                                controller.forget(device.id, for: direction)
                            }
                        }
                        .labelStyle(.iconOnly)
                        .help(tr("Forget %@", device.name))
                    }
                }
            }
        }
    }

    private func invalidateDrag() {
        dropTarget = nil
        orderID = UUID()
    }

    // Wrap the actions before they squeeze a device name down to a few letters.
    private func deviceRow<Actions: View>(
        _ device: AudioDevice, @ViewBuilder actions: () -> Actions
    ) -> some View {
        let controls = HStack(spacing: 8, content: actions).fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                deviceLabel(device).frame(minWidth: 144, alignment: .leading)
                controls
            }
            VStack(alignment: .leading, spacing: 5) {
                deviceLabel(device)
                controls.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.vertical, 3)
        }
    }

    private func availableRow(_ device: AudioDevice, pinned: [AudioDevice]) -> some View {
        let pin = device.pinAction(in: pinned)
        let promote = pinned.contains(where: \.isConnected)
        return deviceRow(device) {
            if !device.isCurrent && device.isConnected {
                Button(promote ? tr("Use & Pin First") : tr("Use")) {
                    try? controller.select(device.id, for: direction)
                }
                .fixedSize()
                .accessibilityLabel(
                    promote ? tr("Use %@ and pin it first", device.name) : tr("Use %@", device.name))
            }
            Button(pin.title, systemImage: "pin") {
                try? controller.setPinned(true, id: device.id, for: direction)
            }
            .fixedSize()
            .accessibilityLabel(tr("%@ · %@", pin.title, device.name))
            .accessibilityHint(pin.help)
            .help(pin.help)
        }
    }

    @ViewBuilder private func priorityRow(_ device: AudioDevice, pinned: [AudioDevice]) -> some View {
        if let rank = device.priority {
            let pin = device.pinAction(in: pinned)
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    if pinned.count > 1 {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: String(rank))
                        .font(.settingsLabel.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 14)
                        .accessibilityLabel(tr("Priority %@", String(rank)))
                    deviceLabel(device)
                }
                .contentShape(.rect)
                .draggable(
                    PriorityDrag.self, item: pinned.count > 1 ? PriorityDrag(order: orderID, rank: rank) : nil
                )
                .dragConfiguration(
                    .init(
                        operationsWithinApp: .init(allowCopy: false, allowMove: true),
                        operationsOutsideApp: .init(allowCopy: false)
                    ))
                if pinned.count > 1 {
                    ControlGroup {
                        Button(tr("Move %@ up", device.name), systemImage: "chevron.up") {
                            try? controller.movePinned(device.id, to: rank - 2, for: direction)
                        }
                        .disabled(rank == 1)
                        .help(tr("Increase priority"))
                        Button(tr("Move %@ down", device.name), systemImage: "chevron.down") {
                            try? controller.movePinned(device.id, to: rank, for: direction)
                        }
                        .disabled(rank == pinned.count)
                        .help(tr("Decrease priority"))
                    }
                    .labelStyle(.iconOnly)
                    .fixedSize()
                }
                Button(pin.title, systemImage: "pin.slash") {
                    try? controller.setPinned(false, id: device.id, for: direction)
                }
                .labelStyle(.iconOnly)
                .accessibilityLabel(pin.help)
                .help(pin.help)
            }
            .background {
                if dropTarget == device.id {
                    RoundedRectangle(cornerRadius: 6).fill(accent.opacity(0.13))
                        .padding(.horizontal, -6).padding(.vertical, -2)
                }
            }
            .dropDestination(for: PriorityDrag.self, isEnabled: pinned.count > 1) { items, session in
                dropTarget = nil
                guard session.localSession != nil, items.count == 1, let item = items.first,
                    item.order == orderID, item.rank != rank, (1...pinned.count).contains(item.rank)
                else { return }
                try? controller.movePinned(pinned[item.rank - 1].id, to: rank - 1, for: direction)
            }
            .dropConfiguration { .init(operation: $0.localSession == nil ? .forbidden : .move) }
            .onDropSessionUpdated { session in
                if session.localSession != nil, session.phase == .entering || session.phase == .active {
                    dropTarget = device.id
                } else if dropTarget == device.id {
                    dropTarget = nil
                }
            }
        }
    }

    private func deviceLabel(_ device: AudioDevice) -> some View {
        HStack(spacing: 8) {
            SettingsIconLabel(device.name, device.symbol)
                .foregroundStyle(device.isConnected ? Color.primary : Color.secondary)
                .help(device.name)
            Spacer(minLength: 0)
            if !device.isConnected {
                if controller.isPresent(device.id, for: direction) {
                    Text(tr("Unavailable")).font(.settingsLabel).foregroundStyle(.secondary)
                } else if let date = controller.lastSeen(device.id, for: direction) {
                    Text(
                        tr(
                            "Last seen %@",
                            date.formatted(.dateTime.year().month().day().locale(AirL10n.locale)))
                    )
                    .font(.settingsLabel)
                    .foregroundStyle(.secondary)
                    .help(
                        date.formatted(.dateTime.year().month().day().hour().minute().locale(AirL10n.locale)))
                } else {
                    Text(tr("Offline")).font(.settingsLabel).foregroundStyle(.secondary)
                }
            } else if device.isCurrent {
                Label(tr("Default"), systemImage: "checkmark")
                    .font(.settingsLabel.weight(.medium))
                    .foregroundStyle(.tint)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// A drag cannot disclose a hardware UID or change a different list.
private struct PriorityDrag: Identifiable, Codable, Transferable {
    let order: UUID
    let rank: Int
    var id: Int { rank }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json).visibility(.ownProcess)
    }
}

extension AudioDirection {
    var title: String {
        switch self {
        case .input: tr("Input")
        case .output: tr("Output")
        case .camera: tr("Camera")
        }
    }
}
