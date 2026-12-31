import AppKit
import ServiceManagement
import SwiftUI

/// Permission checks must not trigger an action, read the clipboard or request control.
struct PermissionSettings: View {
    let preferences: Preferences
    struct Choices {
        let history: Bool
        let paste: Bool
    }

    var setup: Choices?
    private var savesHistory: Bool { setup?.history ?? preferences.clipboardEnabled }
    private var pastes: Bool { setup?.paste ?? preferences.directPasteEnabled }
    @State private var paste = PasteAccess.current
    @State private var automation: [AutomationTarget: AutomationAccess] = [:]
    @State private var refresh = 0
    @State private var path: String?

    var body: some View {
        SettingsPage {
            Section {
                permission(
                    tr("Save clipboard history"), symbol: "clipboard",
                    status: clipboardStatus, detail: clipboardHelp
                ) {
                    if savesHistory, let history = preferences.history, history.hasEnabledTypes,
                        !history.isPaused, history.accessBehavior != .default
                    {
                        privacyButton(tr("Paste from Other Apps"), identifier: "Privacy_Pasteboard")
                    }
                }
                permission(
                    tr("Paste directly"), symbol: "arrow.turn.down.left",
                    status: pastes ? paste.status : tr("Off"),
                    detail: pastes ? paste.guide : tr("Click or press Return to copy. Paste with %@.", "⌘V")
                ) {
                    if pastes {
                        Button(paste.manageTitle) {
                            if !PasteAccess.openSettings() { path = PasteAccess.paneName }
                        }
                    }
                }
            } header: {
                Text(tr("Clipboard"))
            } footer: {
                if let path {
                    Text(tr("Open System Settings → Privacy & Security → %@.", path))
                } else if pastes {
                    Text(tr("You can copy with %@ even without direct paste.", "⌘C"))
                }
            }

            Section {
                ForEach(AutomationTarget.allCases, id: \.self) { target in
                    let access = automation[target] ?? .unknown
                    let isFinder = target == .finder
                    let enabled =
                        isFinder
                        ? preferences.isCommandEnabled("emptyTrash")
                        : ["toggleTheme", "lightMode", "darkMode"].contains {
                            preferences.isCommandEnabled($0)
                        }
                    permission(
                        isFinder ? tr("Empty Trash") : tr("System Appearance"),
                        symbol: isFinder ? "trash" : "circle.lefthalf.filled",
                        status: enabled ? access.label : tr("Off"),
                        detail: isFinder
                            ? trashDetail
                            : tr("System Events changes the Mac’s light or dark appearance.")
                    ) {
                        EmptyView()
                    }
                }
                HStack(alignment: .center, spacing: 12) {
                    Text(
                        tr(
                            "macOS asks when you first use these actions. To restore access, enable the app under Air in Automation."
                        )
                    )
                    .font(.settingsNote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    privacyButton(tr("Automation"), identifier: "Privacy_Automation")
                        .fixedSize()
                }
                .padding(.vertical, 3)
            } header: {
                Text(tr("Automation"))
            }

            if setup == nil {
                Section(tr("Login Items")) {
                    permission(
                        tr("Open at login"), symbol: "power",
                        status: loginStatus,
                        detail: tr(
                            "Change startup in General. If approval is required, allow Air in Login Items.")
                    ) {
                        Button(tr("Open Login Items…")) { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
            }
        }
        .task(id: refresh) {
            paste = .current
            preferences.history?.refreshAccess()
            if setup == nil { preferences.refreshLoginStatus() }
            for target in AutomationTarget.allCases {
                let value = await AutomationAccess.current(for: target)
                guard !Task.isCancelled else { return }
                automation[target] = value
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            refresh &+= 1
        }
    }

    private var trashDetail: String {
        preferences.confirmations[.emptyTrash]
            ? tr("Finder empties the Trash after you confirm.")
            : tr("Air sends the request to Finder immediately. Items are permanently deleted.")
    }

    private var clipboardHelp: String {
        guard let history = preferences.history else {
            return tr("Clipboard storage is unavailable. Check Air Settings after setup.")
        }
        guard savesHistory else { return tr("Air won’t save new copies.") }
        if history.isPaused { return tr("Recording is paused. Resume in Air Settings → Clipboard.") }
        if !history.hasEnabledTypes { return tr("Turn on text, images or file links to save new items.") }
        return history.accessBehavior.historyGuidance
            ?? tr("History stays on this Mac. Turning off recording keeps saved items until they expire.")
    }

    private var clipboardStatus: String {
        guard let history = preferences.history else { return tr("Clipboard History Unavailable") }
        if !savesHistory || history.isPaused || !history.hasEnabledTypes { return tr("Off") }
        if !history.accessBehavior.permitsHistoryPolling { return tr("Permission needed") }
        return history.accessBehavior == .alwaysAllow ? tr("Allowed") : tr("Ask on first use")
    }

    private var loginStatus: String {
        switch preferences.loginStatus {
        case .enabled: tr("Allowed")
        case .requiresApproval: tr("Permission needed")
        default: tr("Off")
        }
    }

    private func permission<Control: View>(
        _ title: String, symbol: String, status: String, detail: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol)
                .font(.settingsLabel)
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.settingsLabel)
                Text(detail)
                    .font(.settingsNote)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: 166, maxWidth: .infinity, alignment: .leading)
            let state = Text(status).font(.settingsLabel).foregroundStyle(.secondary)
            let action = control().fixedSize()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    state
                    action
                }.fixedSize()
                VStack(alignment: .trailing, spacing: 4) {
                    state
                    action
                }
            }
        }
        .accessibilityElement(children: .contain)
        .padding(.vertical, 4)
    }

    private func privacyButton(_ title: String, identifier: String) -> some View {
        Button(tr("Open Settings…")) {
            let pane = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?"
            guard let url = URL(string: pane + identifier), NSWorkspace.shared.open(url) else {
                path = title
                return
            }
        }
        .accessibilityLabel(tr("Open System Settings → Privacy & Security → %@.", title))
        .help(tr("Open System Settings → Privacy & Security → %@.", title))
    }
}

extension NSPasteboard.AccessBehavior {
    var historyGuidance: String? {
        // macOS lists Air in Paste from Other Apps only after the initial request.
        if self == .default {
            return tr("On your first copy after setup, choose Always Allow if macOS asks.")
        }
        return permitsHistoryPolling ? nil : tr("In Paste from Other Apps, choose Always Allow for Air.")
    }
}

extension AutomationAccess {
    var label: String {
        switch self {
        case .allowed: tr("Allowed")
        case .denied: tr("Permission needed")
        case .notDetermined: tr("Ask on first use")
        case .unknown: tr("Not checked")
        }
    }
}

extension PasteAccess {
    var status: String {
        switch self {
        case .unavailable: tr("Permission needed")
        case .selectedApps: tr("Selected apps")
        case .keyboard: tr("Ready")
        }
    }

    static var paneName: String {
        if #available(macOS 27.3, *) { return tr("System & App Protection Override") }
        if #available(macOS 27, *) { return tr("Device Control and Data Access") }
        return tr("Accessibility")
    }

    var manageTitle: String {
        if #available(macOS 27.3, *) { return tr("Choose Apps…") }
        return tr("Open Privacy Settings…")
    }

    var guide: String {
        if #available(macOS 27.3, *), self == .unavailable {
            return tr("Choose an item in Air and allow the destination app when macOS asks.") + " "
                + tr("In %@, click +, add Air and choose the apps you paste into.", Self.paneName)
        }
        return guidance
    }

    var guidance: String {
        switch self {
        case .keyboard: return tr("Click or press Return to paste into the last app.")
        case .selectedApps:
            return tr("Click or press Return to paste in allowed apps. Use %@ if Paste is unavailable.", "⌘V")
        case .unavailable:
            if #available(macOS 27.3, *) {
                return tr("Choose an item in Air and allow the destination app when macOS asks.") + " "
                    + tr("If needed, paste with %@.", "⌘V")
            }
            return tr(
                "Enable Air in %@ to paste with a click or Return. Until then, use %@.", Self.paneName, "⌘V")
        }
    }
}
