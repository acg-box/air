import Foundation

enum ShortcutScope: String, CaseIterable {
    case all = "All"
    case assigned = "Assigned"
    case unassigned = "Unassigned"
}

struct ShortcutFilter: Equatable {
    var text = ""
    var key: Hotkey?
    var scope: ShortcutScope = .all

    @MainActor func matches(_ action: ShortcutAction, shortcut: Hotkey?, keywords: [String]? = nil) -> Bool {
        if scope == .assigned && shortcut == nil { return false }
        if scope == .unassigned && shortcut != nil { return false }
        // A recorded combination must match the physical key even across input languages.
        if let key { return key == shortcut }
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return true }
        let names =
            ([action.title, action.launcherTitle] + action.synonyms
            + (keywords ?? CommandKeywords.defaults[action.id]))
            .joined(separator: " ")
        if query.split(whereSeparator: \.isWhitespace).allSatisfy({ names.localizedStandardContains($0) }) {
            return true
        }
        guard let shortcut else { return false }
        let requested = Self.parts(query)
        let actual = Self.parts(shortcut.displayString)
        // A complete combination excludes extra modifiers. A key or modifier alone filters broadly.
        if requested.count > 1 && !requested.isSubset(of: Self.modifiers) { return requested == actual }
        return !requested.isEmpty && requested.isSubset(of: actual)
    }

    private static let modifiers: Set<String> = ["⌘", "⌃", "⌥", "⇧"]
    private static let names = [
        "cmd": "⌘", "command": "⌘", "control": "⌃", "ctrl": "⌃", "option": "⌥", "opt": "⌥",
        "alt": "⌥", "shift": "⇧", "spacebar": "space", "空格": "space", "␣": "space",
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
    var launcherTitle: String {
        switch id {
        case "df": "Define a Word"
        case "sp": "Check Spelling"
        case "=": "Calculate"
        case "open": "Search Files"
        default: SystemAction(rawValue: id)?.description.0 ?? title
        }
    }

    var synonyms: [String] {
        let aliases = CommandKeywords.defaults[id]
        return searchAliases.filter { !aliases.contains($0) }
    }

    private var searchAliases: [String] {
        switch id {
        case "search": ["launcher", "启动器", "呼出"]
        case "clip": ["clipboard", "history", "paste", "剪贴板", "剪切板", "粘贴"]
        case "in": ["microphone", "mic", "sound input", "麦克风", "输入"]
        case "out": ["speakers", "sound output", "耳机", "输出"]
        case "audio": ["sound", "音频", "设备"]
        case "axe": ["kill", "processes", "force quit", "结束进程", "杀进程"]
        case "quit": ["running apps", "退出应用"]
        case "df": ["dictionary", "define", "查词", "词典", "字典"]
        case "sp": ["spell", "check spelling", "拼写"]
        case "=": ["calculator", "math", "计算器"]
        case "open": ["files", "文件"]
        case "find": ["reveal", "show in finder", "访达", "显示文件"]
        case "google": ["web search", "网页搜索", "谷歌"]
        case "ts": ["timestamp", "unix", "时间戳"]
        case "ip": ["address", "network", "ip地址"]
        default: SystemAction(rawValue: id)?.description.2 ?? []
        }
    }
}
