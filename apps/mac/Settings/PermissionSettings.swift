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
                    if savesHistory {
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
                    permission(
                        isFinder ? tr("Empty Trash") : tr("Toggle System Appearance"),
                        symbol: isFinder ? "trash" : "circle.lefthalf.filled",
                        status: access.label,
                        detail: isFinder
                            ? tr("Finder empties the Trash after you confirm.")
                            : tr("System Events changes the Mac’s light or dark appearance.")
                    ) {
                        EmptyView()
                    }
                }
            } header: {
                HStack {
                    Text(tr("Automation"))
                    Spacer()
                    privacyButton(tr("Automation"), identifier: "Privacy_Automation")
                        .buttonStyle(.link)
                }
            } footer: {
                Text(
                    tr(
                        "macOS asks when you first use these actions. To restore access, enable the app under Air in Automation."
                    ))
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

    private var clipboardHelp: String {
        if preferences.history == nil {
            return tr("Clipboard storage is unavailable. Check Air Settings after setup.")
        }
        guard savesHistory else { return tr("Air won’t save new copies.") }
        if preferences.history?.accessBehavior == .alwaysAllow {
            return tr("History stays on this Mac. Turning off recording keeps saved items until they expire.")
        }
        return tr("In Paste from Other Apps, choose Always Allow for Air.")
    }

    private var clipboardStatus: String {
        guard let history = preferences.history else { return tr("Clipboard History Unavailable") }
        if !savesHistory { return tr("Off") }
        switch history.accessBehavior {
        case .alwaysAllow: return tr("Allowed")
        case .alwaysDeny, .ask: return tr("Permission needed")
        default: return tr("System default")
        }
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
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    SettingsIconLabel(title, symbol)
                    Text(status).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(detail)
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 26)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            control().fixedSize()
        }
        .padding(.vertical, 3)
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
