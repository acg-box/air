import SwiftUI

struct ShortcutRow: View {
    let preferences: Preferences
    let action: ShortcutAction

    var body: some View {
        SettingsActionRow {
            if let preset = action.initial, preset != preferences.shortcut(action) {
                Button("Use \(preset.displayString)") {
                    do {
                        try set(preset)
                        preferences.settingsMessage = nil
                    } catch {
                        preferences.settingsMessage =
                            "\(preset.displayString) · \(error.localizedDescription)"
                    }
                }
                .buttonStyle(.link)
                .foregroundStyle(Color.accentColor)
                .fixedSize()
                .accessibilityLabel("Use \(preset.displayString) for \(action.title)")
                .help("Release this shortcut in other apps first.")
            }
            HotkeyRecorder(
                action.title, shortcut: preferences.shortcut(action), manager: preferences.keys
            ) {
                try set($0)
            }
        } label: {
            Label(action.title, systemImage: action.symbol)
            if let conflict = preferences.conflicts[action.id] {
                Label(conflict, systemImage: "exclamationmark.triangle")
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
                "“\(owner.title)” uses this shortcut. Clear it in Shortcuts or choose another.")
        }
    }
}
