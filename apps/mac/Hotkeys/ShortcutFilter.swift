import Foundation

enum ShortcutScope: CaseIterable {
    case all, assigned, unassigned

    var title: String {
        switch self {
        case .all: tr("All")
        case .assigned: tr("Assigned")
        case .unassigned: tr("Unassigned")
        }
    }
}

struct ShortcutFilter: Equatable {
    var text = ""
    var key: Hotkey?
    var scope: ShortcutScope = .all

    @MainActor func matches(_ action: ShortcutAction, shortcut: Hotkey?, keyword: String? = nil) -> Bool {
        if scope == .assigned && shortcut == nil { return false }
        if scope == .unassigned && shortcut != nil { return false }
        // A recorded combination must match the physical key even across input languages.
        if let key { return key == shortcut }
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return true }
        let word = (keyword ?? CommandKeywords.defaults[action.id]).lowercased()
        var titles = [action.title, action.englishTitle, action.launcherTitle, action.englishLauncherTitle]
        // Keep searches for the Paste setting local to shortcut configuration.
        if action.id == "clip" { titles += [tr("Paste"), "Paste"] }
        let names = (titles + action.synonyms + [word]).joined(separator: " ")
        if query.split(whereSeparator: \.isWhitespace).allSatisfy({
            names.localizedStandardContains($0) || Self.isAbbreviation($0, of: word)
        }) {
            return true
        }
        guard let shortcut else { return false }
        let requested = Self.parts(query)
        let actual = Self.parts(shortcut.displayString)
        // A complete combination excludes extra modifiers. A key or modifier alone filters broadly.
        if requested.count > 1 && !requested.isSubset(of: Self.modifiers) { return requested == actual }
        return !requested.isEmpty && requested.isSubset(of: actual)
    }

    // Match df in define. Only abbreviate the current keyword, so a renamed command loses its shorthand.
    private static func isAbbreviation(_ token: Substring, of keyword: String) -> Bool {
        var remaining = token.lowercased()[...]
        guard remaining.count >= 2, remaining.first == keyword.first else { return false }
        for letter in keyword where remaining.first == letter { remaining.removeFirst() }
        return remaining.isEmpty
    }

    private static let modifiers: Set<String> = ["⌘", "⌃", "⌥", "⇧"]
    private static let names = [
        "cmd": "⌘", "command": "⌘", "control": "⌃", "ctrl": "⌃", "option": "⌥", "opt": "⌥",
        "alt": "⌥", "shift": "⇧", "spacebar": "space", "␣": "space",
        "return": "↩", "enter": "↩", "tab": "⇥", "esc": "⎋", "escape": "⎋",
        "delete": "⌫", "backspace": "⌫", "forwarddelete": "⌦", "fwddelete": "⌦",
        "home": "↖", "end": "↘", "pageup": "⇞", "pgup": "⇞", "pagedown": "⇟", "pgdn": "⇟",
        "keypadenter": "⌤", "numpadenter": "⌤", "keypadclear": "clear", "numpadclear": "clear",
        "left": "←", "right": "→", "up": "↑", "down": "↓",
        "leftarrow": "←", "rightarrow": "→", "uparrow": "↑", "downarrow": "↓",
    ]

    private static func parts(_ value: String) -> Set<String> {
        var text = value.lowercased()
        for symbol in modifiers {
            text = text.replacingOccurrences(of: symbol, with: " \(symbol) ")
        }
        var parts = Set<String>()
        var key = ""
        // A shortcut has one key. Resolve multiword names such as Page Up before matching Up.
        for word in text.split(whereSeparator: { $0.isWhitespace || $0 == "+" }) {
            let symbol = names[String(word)] ?? String(word)
            if modifiers.contains(symbol) {
                parts.insert(symbol)
            } else {
                key.append(contentsOf: word)
            }
        }
        if !key.isEmpty { parts.insert(names[key] ?? key) }
        if text.hasSuffix("+") { parts.insert("+") }
        return parts
    }
}

extension ShortcutAction {
    var englishLauncherTitle: String {
        switch id {
        case "df": "Define a Word"
        case "sp": "Check Spelling"
        case "=": "Calculate"
        case "open": "Search Files"
        default: SystemAction(rawValue: id)?.englishTitle ?? englishTitle
        }
    }

    var launcherTitle: String {
        switch id {
        case "df": tr("Define a Word")
        case "sp": tr("Check Spelling")
        case "=": tr("Calculate")
        case "open": tr("Search Files")
        default: SystemAction(rawValue: id)?.description.0 ?? title
        }
    }

    var synonyms: [String] {
        let terms =
            switch id {
            case "search": ["launcher"]
            case "in": ["microphone", "sound input"]
            case "out": ["speakers", "sound output"]
            case "audio": ["sound"]
            case "axe": ["processes", "force quit"]
            case "quit": ["running apps"]
            case "=": ["math"]
            case "find": ["show in finder"]
            case "google": ["web search"]
            case "ts": ["unix"]
            case "ip": ["network"]
            default: SystemAction(rawValue: id)?.description.2 ?? []
            }
        let keyword = CommandKeywords.defaults[id]
        return terms.filter { $0.caseInsensitiveCompare(keyword) != .orderedSame }
    }
}
