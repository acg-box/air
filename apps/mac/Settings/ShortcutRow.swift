import SwiftUI

struct ShortcutRow: View {
    let preferences: Preferences
    let action: ShortcutAction
    var showKeyword = false
    var didSave: () -> Void = {}

    private var enabled: Binding<Bool> {
        Binding(
            get: { preferences.isCommandEnabled(action.id) },
            set: { preferences.setCommandEnabled($0, for: action.id) })
    }

    var body: some View {
        SettingsActionRow {
            if let preset = action.initial, preset != preferences.shortcut(action) {
                Button(tr("Use %@", preset.displayString)) {
                    do {
                        try set(preset)
                        preferences.settingsIssue = nil
                    } catch {
                        preferences.settingsIssue = .shortcut(preset, error)
                    }
                }
                .settingsAction()
                .fixedSize()
                .accessibilityLabel(tr("Use %@ for %@", preset.displayString, action.title))
                .help(tr("Release this shortcut in other apps first."))
            }
            if showKeyword {
                KeywordRow(preferences: preferences, action: action, didSave: didSave)
            }
            HotkeyRecorder(
                action.title, shortcut: preferences.shortcut(action), manager: preferences.keys
            ) {
                try set($0)
            }
            .frame(minWidth: showKeyword ? 88 : nil, alignment: showKeyword ? .center : .trailing)
            if showKeyword {
                Toggle(tr("“%@” command", action.title), isOn: enabled)
                    .labelsHidden()
                    .controlSize(.mini)
                    .fixedSize()
                    .frame(width: 32)
                    .accessibilityAction { enabled.wrappedValue.toggle() }
                    .help(
                        tr(
                            "Turning off a command hides it from the launcher and disables its shortcut. Clipboard recording and audio settings stay the same."
                        ))
            }
        } label: {
            SettingsIconLabel(action.title, action.symbol)
                .foregroundStyle(enabled.wrappedValue ? Color.primary : Color.secondary)
            if !enabled.wrappedValue && !showKeyword {
                Text(tr("Disabled in Commands"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if let conflict = preferences.conflicts[action.id] {
                Label(conflict.localizedDescription, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func set(_ key: Hotkey?) throws {
        do {
            try preferences.set(key, for: action)
        } catch HotkeyError.duplicate {
            guard let key, let issue = preferences.shortcutConflict(key, excluding: action.id)
            else { throw HotkeyError.duplicate }
            throw issue
        }
    }
}

struct CommandSection: View {
    let preferences: Preferences
    let ids: [String]

    var body: some View {
        Section {
            ForEach(ids, id: \.self) { id in
                if let action = preferences.actions.first(where: { $0.id == id }) {
                    ShortcutRow(preferences: preferences, action: action, showKeyword: true)
                }
            }
        } header: {
            Text(tr("Keywords & Shortcuts"))
        }
    }
}
