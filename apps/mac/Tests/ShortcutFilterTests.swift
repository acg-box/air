import AppKit
import Carbon.HIToolbox

@MainActor func testShortcutFilter() {
    testSettingsActionGroups()
    let clip = ShortcutAction("clip", "Clipboard History", "clipboard")
    let mic = ShortcutAction("in", "Audio Input", "mic")
    let lock = ShortcutAction("lockScreen", "Lock Screen", "lock")
    let shifted = Hotkey(keyCode: UInt16(kVK_Space), modifiers: [.command, .shift])
    let v = UInt16(kVK_ANSI_V)
    let letter = Hotkey(keyCode: v, modifiers: []).displayString
    let paste = Hotkey(keyCode: v, modifiers: [.option, .shift])

    for name in ["clip", "History clip", clip.title] {
        precondition(ShortcutFilter(text: name).matches(clip, shortcut: nil))
    }
    for language in InterfaceLanguage.allCases where language != .system {
        AirL10n.select(language)
        defer { AirL10n.select(.english) }
        let operation = ShortcutFilter(text: tr("Paste"))
        precondition(!operation.matches(clip, shortcut: nil))
        precondition(!operation.matches(clip, shortcut: paste))
        precondition(ShortcutFilter(text: clip.title).matches(clip, shortcut: paste))
    }
    for name in ["  AUDIO  ", "input", "in", mic.title] {
        precondition(ShortcutFilter(text: name).matches(mic, shortcut: nil))
    }
    precondition(ShortcutFilter(text: lock.title).matches(lock, shortcut: nil))
    precondition(!ShortcutFilter(text: "Microphone").matches(clip, shortcut: nil))
    for (id, title, launcherTitle) in [
        ("df", "Dictionary", "Define a Word"), ("sp", "Spelling", "Check Spelling"),
        ("=", "Calculator", "Calculate"), ("open", "File Search", "Search Files"),
        ("darkMode", "Dark Mode", "Switch macOS to Dark Mode"), ("custom", "Custom Tool", "Custom Tool"),
    ] {
        let action = ShortcutAction(id, title, "star")
        precondition(action.englishLauncherTitle == launcherTitle)
        for name in [title, launcherTitle, action.title, action.launcherTitle] {
            precondition(ShortcutFilter(text: name).matches(action, shortcut: nil))
        }
    }
    precondition(!ShortcutFilter(text: "microphone").matches(mic, shortcut: nil))
    precondition(!ShortcutFilter(text: "launcher").matches(.openAir, shortcut: .commandSpace))
    let dictionary = ShortcutAction("df", "Dictionary", "book")
    for abbreviation in ["df", "DFN", "df word"] {
        precondition(ShortcutFilter(text: abbreviation).matches(dictionary, shortcut: nil))
    }
    let shorthand = ShortcutFilter(text: "df")
    precondition(!shorthand.matches(dictionary, shortcut: nil, keyword: "lookup"))
    precondition(!shorthand.matches(mic, shortcut: nil, keyword: "studiofx"))
    precondition(shorthand.matches(mic, shortcut: nil, keyword: "df"))
    precondition(!ShortcutFilter(text: "fd").matches(dictionary, shortcut: nil))
    let custom = ShortcutFilter(text: "studio input")
    precondition(!custom.matches(mic, shortcut: nil))
    precondition(custom.matches(mic, shortcut: nil, keyword: "studio"))

    for name in ["⌘Space", "cmd+space", "Command Space", "CMD + Spacebar"] {
        let filter = ShortcutFilter(text: name)
        precondition(filter.matches(.openAir, shortcut: .commandSpace))
        precondition(!filter.matches(.openAir, shortcut: shifted))
        precondition(!filter.matches(.openAir, shortcut: nil))
    }
    for name in ["opt shift \(letter)", "Shift + Alt + \(letter)", paste.displayString] {
        precondition(ShortcutFilter(text: name).matches(clip, shortcut: paste))
    }
    precondition(ShortcutFilter(text: "⌘").matches(clip, shortcut: shifted))
    precondition(
        ShortcutFilter(text: "F12").matches(clip, shortcut: Hotkey(keyCode: UInt16(kVK_F12), modifiers: [])))
    for (code, aliases) in [
        (kVK_Home, ["Home"]), (kVK_End, ["End"]), (kVK_PageUp, ["Page Up", "PgUp"]),
        (kVK_PageDown, ["PageDown", "Page Down", "PgDn"]), (kVK_ForwardDelete, ["Forward Delete"]),
        (kVK_Delete, ["Backspace"]), (kVK_ANSI_KeypadEnter, ["Keypad Enter", "NumpadEnter"]),
        (kVK_ANSI_KeypadClear, ["Keypad Clear"]), (kVK_UpArrow, ["Up Arrow"]),
    ] {
        let shortcut = Hotkey(keyCode: UInt16(code), modifiers: [.control, .option])
        for alias in aliases {
            precondition(ShortcutFilter(text: alias).matches(clip, shortcut: shortcut))
            precondition(ShortcutFilter(text: "Ctrl + Alt + \(alias)").matches(clip, shortcut: shortcut))
            precondition(!ShortcutFilter(text: "Alt \(alias)").matches(clip, shortcut: shortcut))
        }
    }
    let arrow = Hotkey(keyCode: UInt16(kVK_UpArrow), modifiers: .option)
    precondition(!ShortcutFilter(text: "Page Up").matches(clip, shortcut: arrow))

    let recorded = ShortcutFilter(text: "clip", key: .commandSpace)
    precondition(recorded.matches(.openAir, shortcut: .commandSpace))
    precondition(!recorded.matches(clip, shortcut: shifted))
    precondition(!recorded.matches(clip, shortcut: .optionSpace))
    precondition(!recorded.matches(clip, shortcut: nil))
    precondition(ShortcutFilter(scope: .assigned).matches(clip, shortcut: paste))
    precondition(!ShortcutFilter(scope: .assigned).matches(clip, shortcut: nil))
    precondition(ShortcutFilter(scope: .unassigned).matches(.openAir, shortcut: nil))
    precondition(!ShortcutFilter(scope: .unassigned).matches(clip, shortcut: paste))
}

private func testSettingsActionGroups() {
    let ids = Set(CommandKeywords.defaults.table.keys)
    let actions = ids.sorted().map { ShortcutAction($0, $0, "star") } + [.openAir]
    let groups = SettingsActionGroup.allCases
    let displayed = groups.flatMap { $0.actions(in: actions) }.map(\.id)
    precondition(Set(displayed) == ids && displayed.count == ids.count)

    let filtered = actions.filter { ["axe", "clip", "quit", "in", "open"].contains($0.id) }
    precondition(
        groups.flatMap { $0.actions(in: filtered) }.map(\.id) == ["clip", "open", "in", "quit", "axe"])
    precondition(SettingsActionGroup.system.actions(in: filtered).isEmpty)
}
