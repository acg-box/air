import SwiftUI

struct ShortcutRow: View {
    let preferences: Preferences
    let action: ShortcutAction
    var showKeyword = false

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
                .buttonStyle(.link)
                .foregroundStyle(Color.accentColor)
                .fixedSize()
                .accessibilityLabel(tr("Use %@ for %@", preset.displayString, action.title))
                .help(tr("Release this shortcut in other apps first."))
            }
            if showKeyword {
                KeywordRow(preferences: preferences, action: action, inline: true)
                    .frame(maxWidth: 130, alignment: .trailing)
            }
            HotkeyRecorder(
                action.title, shortcut: preferences.shortcut(action), manager: preferences.keys
            ) {
                try set($0)
            }
            .frame(minWidth: showKeyword ? 82 : nil, alignment: .trailing)
        } label: {
            SettingsIconLabel(action.title, action.symbol)
            if let conflict = preferences.conflicts[action.id] {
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
            guard let key,
                let owner = preferences.actions.first(where: {
                    $0.id != action.id && preferences.shortcut($0) == key
                })
            else { throw HotkeyError.duplicate }
            throw MacActionFailure(
                tr("“%@” uses this shortcut. Clear it in Shortcuts or choose another.", owner.title))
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
