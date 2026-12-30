import SwiftUI

enum CommandColumns {
    static let shortcut: CGFloat = 96
    static let toggle: CGFloat = 36

    /// Size the whole column from the saved keywords so filtering and typing do not move the fields.
    static func keyword(for keywords: CommandKeywords, paneWidth: CGFloat) -> CGFloat {
        let length = keywords.table.values.map(\.utf8.count).max() ?? 0
        let font = NSFont.monospacedSystemFont(
            ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular)
        let cell = ("0" as NSString).size(withAttributes: [.font: font]).width
        let ideal = ceil(cell * CGFloat(length)) + 36
        // Leave room for the page margins, three column gaps, and a readable action label.
        let available = paneWidth - shortcut - toggle - 2 * 22 - 3 * 10 - 146
        return max(KeywordWidthKey.defaultValue, min(ideal, available))
    }
}

private enum KeywordWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 140
}

extension EnvironmentValues {
    var keywordColumnWidth: CGFloat {
        get { self[KeywordWidthKey.self] }
        set { self[KeywordWidthKey.self] = newValue }
    }
}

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
        if action.id == SystemAction.emptyTrash.rawValue {
            @Bindable var settings = preferences
            VStack(alignment: .leading, spacing: 4) {
                actionRow
                Toggle(tr("Confirm before emptying the Trash"), isOn: $settings.confirmEmptyTrash)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.settingsNote)
                    .disabled(!enabled.wrappedValue)
                    .padding(.leading, 26)
                if enabled.wrappedValue && !preferences.confirmEmptyTrash {
                    Text(tr("Air sends the request to Finder immediately. Items are permanently deleted."))
                        .font(.settingsNote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 26)
                }
            }
        } else {
            actionRow
        }
    }

    private var actionRow: some View {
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
            .frame(
                minWidth: showKeyword ? CommandColumns.shortcut : nil,
                alignment: showKeyword ? .center : .trailing)
            if showKeyword {
                Toggle(tr("“%@” command", action.title), isOn: enabled)
                    .labelsHidden()
                    .controlSize(.mini)
                    .fixedSize()
                    .frame(width: CommandColumns.toggle)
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
                    .font(.settingsNote)
                    .foregroundStyle(.secondary)
            } else if let conflict = preferences.conflicts[action.id] {
                Label(conflict.localizedDescription, systemImage: "exclamationmark.triangle")
                    .font(.settingsNote)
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
