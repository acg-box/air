import AppKit
import Carbon.HIToolbox

@MainActor
func testHotkeys() throws {
    let space = UInt16(kVK_Space)
    let launch = Hotkey(keyCode: space, modifiers: [.option, .capsLock])
    let clip = Hotkey(keyCode: UInt16(kVK_ANSI_C), modifiers: [.shift, .command])
    let replacement = Hotkey(keyCode: space, modifiers: .command)
    let invalid = Hotkey(keyCode: UInt16(kVK_ANSI_A), modifiers: .shift)
    precondition(launch.displayString == "⌥Space")
    precondition(launch == Hotkey(keyCode: space, modifiers: .option))
    precondition(clip.carbonModifiers == UInt32(shiftKey | cmdKey))
    precondition(clip.displayString.hasPrefix("⇧⌘"))
    precondition(!invalid.isValid)
    precondition(!Hotkey(keyCode: .max, modifiers: .command).isValid)
    precondition(!Hotkey(keyCode: UInt16(kVK_Option), modifiers: .control).isValid)
    let f12 = Hotkey(keyCode: UInt16(kVK_F12), modifiers: .function)
    precondition(f12.isValid && f12.displayString == "F12")
    precondition(f12.matchesSystemModifiers(UInt32(kEventKeyModifierFnMask)))
    precondition(!Hotkey(keyCode: space, modifiers: [.function, .command]).isValid)
    precondition(!launch.matchesSystemModifiers(UInt32(optionKey | kEventKeyModifierFnMask)))
    let saved = try JSONEncoder().encode([launch, clip, f12])
    let restored = try JSONDecoder().decode([Hotkey].self, from: saved)
    precondition(restored == [launch, clip, f12])

    precondition(HotkeyInput(code: UInt16(kVK_Escape), modifiers: .capsLock) == .cancel)
    precondition(HotkeyInput(code: UInt16(kVK_Delete), modifiers: []) == .clear)
    precondition(HotkeyInput(code: UInt16(kVK_Tab), modifiers: .shift) == .nextField)
    precondition(HotkeyInput(code: space, modifiers: .option) == .shortcut(launch))

    // Do not register real global shortcuts on the developer's Mac.
    let driver = TestHotkeyDriver()
    let manager = HotkeyManager(driver: driver)
    var received: [String] = []
    manager.onPress = { received.append($0) }
    try manager.set(launch, for: "launcher")
    try manager.set(clip, for: "clipboard")
    let first = driver.keys
    try manager.set(launch, for: "launcher")
    do {
        try manager.set(invalid, for: "launcher")
        preconditionFailure("Plain typing must not become a global shortcut.")
    } catch HotkeyError.invalid {}
    do {
        let paste = Hotkey(keyCode: UInt16(kVK_ANSI_V), modifiers: .command)
        try manager.set(paste, for: "launcher")
        preconditionFailure("Air must not intercept Paste across apps.")
    } catch HotkeyError.standardCommand {}
    do {
        try manager.set(clip, for: "launcher")
        preconditionFailure("Two actions cannot use one shortcut.")
    } catch HotkeyError.duplicate {}
    driver.occupied = replacement
    do {
        try manager.set(replacement, for: "launcher")
        preconditionFailure("A conflict must be visible.")
    } catch HotkeyError.occupied {}
    precondition(driver.keys == first)
    driver.press(launch)
    precondition(received == ["launcher"])
    var recorded: Hotkey?
    manager.recording = { recorded = $0 }
    driver.press(clip)
    precondition(recorded == clip && received == ["launcher"])
    manager.recording = nil
    driver.occupied = nil
    try manager.set(replacement, for: "launcher")
    precondition(driver.keys.count == 2 && driver.keys[launch] == nil)
    if let staleID = first[launch] { driver.onKey?(staleID) }
    driver.press(clip)
    driver.press(replacement)
    precondition(received == ["launcher", "clipboard", "launcher"])
    try manager.set(nil, for: "launcher")
    precondition(driver.keys.count == 1 && driver.keys[replacement] == nil)
    manager.stop()
    precondition(driver.keys.isEmpty)
}

@MainActor
private final class TestHotkeyDriver: HotkeyDriver {
    var onKey: ((UInt32) -> Void)?
    var keys: [Hotkey: UInt32] = [:]
    var occupied: Hotkey?

    func register(_ shortcut: Hotkey, id: UInt32) throws {
        if shortcut == occupied { throw HotkeyError.occupied }
        keys[shortcut] = id
    }

    func unregister(_ id: UInt32) {
        keys = keys.filter { $0.value != id }
    }

    func stop() { keys.removeAll() }

    func press(_ shortcut: Hotkey) {
        if let id = keys[shortcut] { onKey?(id) }
    }
}
