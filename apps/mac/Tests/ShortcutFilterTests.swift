import AppKit
import Carbon.HIToolbox

@MainActor func testShortcutFilter() {
    let clip = ShortcutAction("clip", "Clipboard History", "clipboard")
    let mic = ShortcutAction("in", "Audio Input", "mic")
    let lock = ShortcutAction("lockScreen", "Lock Screen", "lock")
    let shifted = Hotkey(keyCode: UInt16(kVK_Space), modifiers: [.command, .shift])
    let v = UInt16(kVK_ANSI_V)
    let letter = Hotkey(keyCode: v, modifiers: []).displayString
    let paste = Hotkey(keyCode: v, modifiers: [.option, .shift])

    for name in ["clip", "History clip", "剪贴板", "Paste"] {
        precondition(ShortcutFilter(text: name).matches(clip, shortcut: nil))
    }
    for name in ["  AUDIO  ", "麦克风", "in", "mic"] {
        precondition(ShortcutFilter(text: name).matches(mic, shortcut: nil))
    }
    precondition(ShortcutFilter(text: "锁屏").matches(lock, shortcut: nil))
    precondition(!ShortcutFilter(text: "Microphone").matches(clip, shortcut: nil))
    for (id, title, launcherTitle) in [
        ("df", "Dictionary", "Define a Word"), ("sp", "Spelling", "Check Spelling"),
        ("=", "Calculator", "Calculate"), ("open", "File Search", "Search Files"),
        ("darkMode", "Dark Mode", "Switch macOS to Dark Mode"), ("custom", "Custom Tool", "Custom Tool"),
    ] {
        let action = ShortcutAction(id, title, "star")
        precondition(action.launcherTitle == launcherTitle)
        precondition(ShortcutFilter(text: launcherTitle).matches(action, shortcut: nil))
        precondition(ShortcutFilter(text: title).matches(action, shortcut: nil))
    }
    let custom = ShortcutFilter(text: "studio input")
    precondition(!custom.matches(mic, shortcut: nil))
    precondition(custom.matches(mic, shortcut: nil, keywords: ["Studio microphone"]))

    for name in ["⌘Space", "cmd+space", "Command Space", "CMD + 空格"] {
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
