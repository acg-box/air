import AppKit
import Carbon.HIToolbox
import ServiceManagement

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

    let fixture = ShortcutFixture()
    defer {
        fixture.board.releaseGlobally()
        try? FileManager.default.removeItem(at: fixture.directory)
    }
    try fixture.testConflictsAndReset()
    try fixture.testSavedChoices()
}

@MainActor
private struct ShortcutFixture {
    let directory = URL.temporaryDirectory.appending(path: "AirHotkeys-\(UUID())")
    let board = NSPasteboard.withUniqueName()

    func start(_ defaults: MemoryDefaults, login: TestLoginItem = TestLoginItem()) -> (
        Preferences, TestHotkeyDriver
    ) {
        let driver = TestHotkeyDriver()
        let preferences = Preferences(
            defaults: defaults, directory: directory, pasteboard: board, keys: HotkeyManager(driver: driver),
            loginItem: login)
        preferences.registerShortcuts()
        return (preferences, driver)
    }

    let commandSpace = Hotkey(keyCode: UInt16(kVK_Space), modifiers: .command)
    let optionSpace = Hotkey(keyCode: UInt16(kVK_Space), modifiers: .option)
    let secondary = Hotkey(keyCode: UInt16(kVK_F12), modifiers: [])

    func testConflictsAndReset() throws {
        let defaults = MemoryDefaults()
        let login = TestLoginItem()
        let (preferences, driver) = start(defaults, login: login)
        guard let open = preferences.actions.first(where: { $0.id == "search" }),
            let clip = preferences.actions.first(where: { $0.id == "clip" })
        else { preconditionFailure("Missing shortcut actions.") }

        func checkDefaults(_ preferences: Preferences) {
            for action in preferences.actions {
                precondition(preferences.shortcut(action) == (action.id == open.id ? commandSpace : nil))
            }
        }
        checkDefaults(preferences)
        precondition(preferences.needsShortcutSetup && preferences.label(open.id).isEmpty)
        precondition(driver.attempts.isEmpty && login.changes == 0)
        precondition(preferences.clipboardEnabled && preferences.directPasteEnabled)
        guard let history = preferences.history else { preconditionFailure("Missing clipboard history.") }
        precondition(!history.isRunning)
        board.clearContents()
        precondition(board.setString("Before setup", forType: .string))

        driver.occupied = commandSpace
        func expectConflict(_ change: () throws -> Void) throws {
            do {
                try change()
                preconditionFailure("An occupied shortcut must be rejected.")
            } catch HotkeyError.occupied {}
        }
        try expectConflict {
            try preferences.finishSetup(
                shortcut: commandSpace, saveHistory: true, directPaste: false, atLogin: true)
        }
        history.poll()
        precondition(!history.isRunning && history.count == 0)
        precondition(login.changes == 0 && preferences.directPasteEnabled)
        precondition(driver.keys.isEmpty && preferences.needsShortcutSetup)
        precondition(start(defaults).0.needsShortcutSetup)

        try preferences.finishSetup(
            shortcut: optionSpace, saveHistory: true, directPaste: true, atLogin: true)
        precondition(!preferences.needsShortcutSetup && preferences.label(open.id) == "⌥Space")
        precondition(preferences.launchAtLogin && preferences.loginStatus == .requiresApproval)
        login.status = .enabled
        preferences.refreshLoginStatus()
        precondition(preferences.loginStatus == .enabled && login.changes == 1)
        history.poll()
        precondition(history.isRunning && history.count == 0)
        board.clearContents()
        precondition(board.setString("After setup", forType: .string))
        history.poll()
        precondition(history.count == 1)
        history.stop()

        for action in preferences.actions where action.id != open.id {
            try preferences.set(secondary, for: action)
            precondition(preferences.shortcut(action) == secondary && driver.keys[secondary] != nil)
            try preferences.set(nil, for: action)
            precondition(preferences.shortcut(action) == nil && driver.keys[secondary] == nil)
        }
        try preferences.set(secondary, for: clip)
        let previous = driver.keys
        try expectConflict { try preferences.set(commandSpace, for: open) }
        precondition(driver.keys == previous && preferences.label(open.id) == "⌥Space")

        let saved = defaults.data(forKey: "shortcuts")
        preferences.resetShortcuts()
        precondition(preferences.settingsMessage?.contains("⌘Space") == true)
        precondition(driver.keys == previous && defaults.data(forKey: "shortcuts") == saved)
        precondition(preferences.shortcut(open) == optionSpace && preferences.shortcut(clip) == secondary)

        let (restored, restoredDriver) = start(defaults)
        precondition(!restored.needsShortcutSetup && restored.shortcut(open) == optionSpace)
        precondition(restored.shortcut(clip) == secondary)
        precondition(Set(restoredDriver.keys.keys) == [optionSpace, secondary])
        restored.resetShortcuts()
        checkDefaults(restored)
        precondition(!restored.needsShortcutSetup && Set(restoredDriver.keys.keys) == [commandSpace])
        let (reset, resetDriver) = start(defaults)
        checkDefaults(reset)
        precondition(!reset.needsShortcutSetup && resetDriver.attempts == [commandSpace])

        // A secondary action can already own the default key. Transfer its live registration.
        for launchKey: Hotkey? in [nil, optionSpace] {
            let storage = MemoryDefaults()
            let (custom, keys) = start(storage)
            try custom.set(launchKey, for: open)
            try custom.set(commandSpace, for: clip)
            let previousID = keys.keys[commandSpace]
            var pressed: [String] = []
            custom.keys.onPress = { pressed.append($0) }
            keys.press(commandSpace)
            custom.resetShortcuts()
            keys.press(commandSpace)
            precondition(pressed == [clip.id, open.id])
            precondition(keys.keys.count == 1 && keys.keys[commandSpace] == previousID)
            checkDefaults(custom)
            checkDefaults(start(storage).0)
        }

    }

    func testSavedChoices() throws {
        let open = ShortcutAction.openAir
        // Accepting the suggestion and choosing menu-only access are both lasting choices.
        for choice: Hotkey? in [commandSpace, nil] {
            let storage = MemoryDefaults()
            let disabled = TestLoginItem()
            let (fresh, firstDriver) = start(storage, login: disabled)
            try fresh.finishSetup(shortcut: choice, saveHistory: false, directPaste: false, atLogin: false)
            let expected = choice.map { [$0] } ?? []
            precondition(!fresh.needsShortcutSetup && firstDriver.attempts == expected)
            precondition(fresh.history?.isRunning == false && !fresh.launchAtLogin)
            let (reopened, nextDriver) = start(storage, login: disabled)
            precondition(!reopened.needsShortcutSetup && reopened.shortcut(open) == choice)
            precondition(!reopened.clipboardEnabled && !reopened.directPasteEnabled && disabled.changes == 0)
            precondition(nextDriver.attempts == expected)
        }

        let failed = TestLoginItem()
        failed.failRegistration = true
        let (menuOnly, _) = start(MemoryDefaults(), login: failed)
        try menuOnly.finishSetup(shortcut: nil, saveHistory: false, directPaste: true, atLogin: true)
        precondition(
            !menuOnly.needsShortcutSetup && menuOnly.directPasteEnabled && !menuOnly.clipboardEnabled)
        precondition(!menuOnly.launchAtLogin && failed.changes == 1 && menuOnly.settingsMessage != nil)
    }
}

@MainActor
private final class TestLoginItem: LoginItem {
    var status = SMAppService.Status.notRegistered
    var changes = 0
    var failRegistration = false

    func register() throws {
        changes += 1
        if failRegistration { throw CocoaError(.fileWriteNoPermission) }
        status = .requiresApproval
    }

    func unregister() {
        changes += 1
        status = .notRegistered
    }
}

@MainActor
private final class TestHotkeyDriver: HotkeyDriver {
    var onKey: ((UInt32) -> Void)?
    var keys: [Hotkey: UInt32] = [:]
    var attempts: [Hotkey] = []
    var occupied: Hotkey?

    func register(_ shortcut: Hotkey, id: UInt32) throws {
        attempts.append(shortcut)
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
