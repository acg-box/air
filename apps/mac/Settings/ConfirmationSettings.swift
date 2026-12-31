import SwiftUI

extension ConfirmationRule {
    var title: String {
        switch self {
        case .quit: tr("Quit Normally")
        case .forceQuit: tr("Force Quit")
        case .emptyTrash: tr("Empty Trash")
        case .lockScreen: tr("Lock Screen")
        case .sleep: tr("Sleep Mac")
        case .sleepDisplay: tr("Sleep Displays")
        case .clearClipboard, .clearDevices: tr("Clear History")
        case .reduceClipboard: tr("Reduce a limit that could delete saved items")
        case .reduceDevices: tr("Shorten retention and delete older items")
        case .forgetDevice: tr("Forget Device")
        case .resetDevices: confirmationTitle(tr("Reset Device Preferences…"), required: false)
        case .resetLearning: tr("Reset Learning")
        case .resetKeywords: confirmationTitle(tr("Restore Default Keywords…"), required: false)
        case .resetShortcuts: confirmationTitle(tr("Restore Default Shortcuts…"), required: false)
        }
    }

    fileprivate var warning: String? {
        switch self {
        case .emptyTrash: tr("Air sends the request to Finder immediately. Items are permanently deleted.")
        case .forceQuit: tr("Unsaved changes will be lost.")
        default: nil
        }
    }

    static func rules(for command: String) -> [Self] {
        switch command {
        case "axe": [.forceQuit]
        case "quit": [.quit, .forceQuit]
        case SystemAction.emptyTrash.rawValue: [.emptyTrash]
        case SystemAction.lockScreen.rawValue: [.lockScreen]
        case SystemAction.sleep.rawValue: [.sleep]
        case SystemAction.sleepDisplay.rawValue: [.sleepDisplay]
        default: []
        }
    }
}

extension ConfirmationPreferences {
    func binding(_ rule: ConfirmationRule) -> Binding<Bool> {
        Binding(get: { self[rule] }, set: { self[rule] = $0 })
    }
}

struct ConfirmationSettings: View {
    let preferences: Preferences
    private var policy: ConfirmationPreferences { preferences.confirmations }

    var body: some View {
        SettingsPage {
            Section {
                row(.quit)
                row(.forceQuit)
            } header: {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        Text(tr("Air asks for confirmation only for actions you turn on."))
                            .font(.settingsLabel)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(tr("Turn All On")) { policy.enableAll() }
                            .settingsAction().fixedSize()
                            .disabled(policy.allEnabled)
                    }
                    Text(tr("Apps & Processes"))
                }
            }

            Section {
                row(.emptyTrash)
                row(.lockScreen)
                row(.sleep)
                row(.sleepDisplay)
            } header: {
                Text(tr("System"))
            } footer: {
                if policy[.lockScreen] || policy[.sleep] || policy[.sleepDisplay] {
                    Text(tr("For Lock and Sleep, Air only asks on partial matches or custom keywords."))
                }
            }

            Section(tr("Clipboard")) {
                row(.clearClipboard)
                row(.reduceClipboard)
            }
            Section(tr("Devices")) {
                row(.forgetDevice)
                row(.clearDevices)
                row(.reduceDevices)
                row(.resetDevices)
            }
            Section(tr("Restore Defaults")) {
                row(.resetLearning)
                row(.resetKeywords)
                row(.resetShortcuts)
            }
        }
    }

    private func row(_ rule: ConfirmationRule) -> some View {
        ConfirmationSwitch(preferences: preferences, rule: rule)
    }
}

private struct ConfirmationSwitch: View {
    let preferences: Preferences
    let rule: ConfirmationRule
    var command: String?
    private var policy: ConfirmationPreferences { preferences.confirmations }

    @ViewBuilder private func keys(_ id: String, _ key: String) -> some View {
        if command == id || (command == nil && preferences.isCommandEnabled(id)) {
            HStack(spacing: 6) {
                Text(preferences.keywords[id]).font(.settingsNote.monospaced())
                Text(key).font(.settingsNote.weight(.medium))
                    .frame(minWidth: 32, minHeight: 19)
                    .background(.primary.opacity(0.06), in: .rect(cornerRadius: 5))
            }
        }
    }

    var body: some View {
        Toggle(isOn: policy.binding(rule)) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(rule.title)
                    if !policy[rule], let warning = rule.warning {
                        Text(warning).font(.settingsNote).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if rule == .quit {
                    keys("quit", "↩")
                } else if rule == .forceQuit {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) {
                            keys("quit", "⌥↩")
                            keys("axe", "↩")
                        }
                        VStack(alignment: .trailing, spacing: 4) {
                            keys("quit", "⌥↩")
                            keys("axe", "↩")
                        }
                    }
                }
            }
            .padding(.trailing, 6)
        }
        .toggleStyle(SettingsSwitchStyle()).controlSize(.mini)
    }
}

struct CommandConfirmationButton: View {
    let preferences: Preferences
    let action: ShortcutAction
    @State private var showing = false

    var body: some View {
        let rules = ConfirmationRule.rules(for: action.id)
        if !rules.isEmpty {
            let policy = preferences.confirmations
            let count = rules.filter { policy[$0] }.count
            let symbol =
                count == rules.count
                ? "checkmark.shield" : count == 0 ? "shield.slash" : "shield.lefthalf.filled"
            Button {
                showing = true
            } label: {
                Image(systemName: symbol).frame(width: 20, height: 24).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(tr("Confirmations for %@", action.title))
            .accessibilityLabel(tr("Confirmations for %@", action.title))
            .popover(isPresented: $showing) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("Confirmations")).font(.settingsSection)
                    if rules.first == .quit || rules.first == .forceQuit {
                        Text(action.title).font(.settingsNote).foregroundStyle(.secondary)
                    } else if rules.first != .emptyTrash {
                        Text(tr("Partial matches or custom keywords")).font(.settingsNote).foregroundStyle(
                            .secondary)
                    }
                    ForEach(rules, id: \.self) { rule in
                        ConfirmationSwitch(preferences: preferences, rule: rule, command: action.id)
                    }
                    Divider()
                    Button(tr("All Confirmations")) {
                        showing = false
                        preferences.settingsTab = .confirmations
                    }
                    .settingsAction()
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.settingsLabel)
                .padding(16)
                .frame(width: 302)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(SettingsSurface(theme: preferences.glass.theme))
            }
        }
    }
}
