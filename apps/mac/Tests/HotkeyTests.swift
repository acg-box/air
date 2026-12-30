import AppKit
import Carbon.HIToolbox
import ServiceManagement

@MainActor
func testHotkeys() throws {
    testPasteKeyLayouts()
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
    let arrows = [kVK_LeftArrow, kVK_RightArrow, kVK_DownArrow, kVK_UpArrow]
    let localCommands: [(NSEvent.ModifierFlags, [Int])] = [
        (
            .command,
            [
                kVK_ANSI_V, kVK_ANSI_Comma, kVK_ANSI_W, kVK_ANSI_Q, kVK_ANSI_F, kVK_ANSI_H, kVK_ANSI_N,
                kVK_ANSI_P, kVK_ANSI_R, kVK_Return, kVK_Delete, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3,
                kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
                kVK_ANSI_Keypad1, kVK_ANSI_Keypad9,
            ]
        ),
        (.command, arrows),
        (.option, arrows + [kVK_Return, kVK_Delete, kVK_ForwardDelete]),
        (.control, [kVK_ANSI_A, kVK_ANSI_E, kVK_ANSI_K, kVK_ANSI_N, kVK_ANSI_P]),
        ([.shift, .control], [kVK_ANSI_A, kVK_ANSI_E]),
        ([.shift, .command], arrows + [kVK_ANSI_Z]),
        ([.shift, .option], arrows),
    ]
    for (modifiers, codes) in localCommands {
        for code in codes {
            do {
                try manager.set(Hotkey(keyCode: UInt16(code), modifiers: modifiers), for: "launcher")
                preconditionFailure("A global shortcut must not override a local command.")
            } catch HotkeyError.standardCommand {}
        }
    }
    precondition(driver.attempts == [launch, clip] && driver.keys == first)
    precondition(!Hotkey(keyCode: UInt16(kVK_ANSI_A), modifiers: [.control, .option]).isStandardCommand)
    precondition(!Hotkey(keyCode: UInt16(kVK_RightArrow), modifiers: [.option, .command]).isStandardCommand)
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
    try fixture.testMenu()
    try fixture.testConflictsAndReset()
    try fixture.testDisabledShortcuts()
    try fixture.testSavedChoices()
}

@MainActor private func testPasteKeyLayouts() {
    // Read the installed layouts without enabling them or switching the active input source.
    for (name, expected) in [
        ("US", kVK_ANSI_V), ("Dvorak", kVK_ANSI_Period), ("DVORAK-QWERTYCMD", kVK_ANSI_V),
    ] {
        let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout." + name]
        let layouts = TISCreateInputSourceList(filter as CFDictionary, true)?.takeRetainedValue()
        guard let layout = (layouts as? [TISInputSource])?.first else {
            preconditionFailure("Missing keyboard layout \(name)")
        }
        precondition(Hotkey.pasteKeyCode(in: layout) == UInt16(expected), name)
    }
    precondition(Hotkey.pasteKeyCode(in: nil) == nil)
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

    func testMenu() throws {
        let defaults = MemoryDefaults()
        let oldTools = ["clip", "in", "out", "df", "axe", "="]
        defaults.set(oldTools, forKey: "menu.tools")
        let (preferences, driver) = start(defaults)
        precondition(preferences.showInDock && preferences.showInMenuBar)
        var visibilityChanges = 0
        preferences.onMenuBarChange = { visibilityChanges += 1 }
        preferences.showInMenuBar = false
        preferences.showInMenuBar = false
        let hidden = start(defaults).0
        precondition(!hidden.showInMenuBar && hidden.showInDock && visibilityChanges == 1)
        preferences.showInMenuBar = true
        precondition(visibilityChanges == 2 && start(defaults).0.showInMenuBar)
        let delegate = AppDelegate(preferences: preferences)
        let menu = NSMenu(title: "Air")
        func checkMenu(setup: Bool = false, openTitle: String = "Open Air") {
            delegate.menuNeedsUpdate(menu)
            let expected = setup ? ["Set Up Air…", "Quit Air"] : [openTitle, "Settings…", "Quit Air"]
            let items = menu.items
            precondition(items.count == expected.count + 1 && items[expected.count - 1].isSeparatorItem)
            precondition(items.filter { !$0.isSeparatorItem }.map(\.title) == expected)
            precondition(items[0].target === delegate && items[0].action != nil)
            if !setup {
                let settings = items[1]
                precondition(settings.keyEquivalent == "," && settings.keyEquivalentModifierMask == .command)
                precondition(settings.target === delegate && settings.action != nil)
            }
            let quit = items.last!
            precondition(quit.keyEquivalent == "q" && quit.keyEquivalentModifierMask == .command)
            precondition(quit.target === NSApp && quit.action == #selector(NSApplication.terminate(_:)))
        }

        checkMenu(setup: true)
        precondition(menu.items[0].keyEquivalent.isEmpty)
        try preferences.finishSetup(
            shortcut: optionSpace, saveHistory: true, directPaste: false, atLogin: false)
        guard let history = preferences.history else { preconditionFailure("Missing clipboard history.") }
        let clip = preferences.actions.first { $0.id == "clip" }!
        let clipKey = Hotkey(keyCode: UInt16(kVK_ANSI_C), modifiers: [.command, .shift])
        try preferences.set(clipKey, for: clip)
        precondition(history.isRunning && driver.keys[clipKey] != nil)
        checkMenu()
        precondition(menu.items[0].keyEquivalent == " " && menu.items[0].keyEquivalentModifierMask == .option)
        history.isPaused = true
        checkMenu()
        history.isPaused = false
        preferences.clipboardEnabled = false
        checkMenu()

        // A saved shortcut can be unavailable after a restart. Do not advertise it.
        preferences.keys.stop()
        driver.occupied = optionSpace
        preferences.registerShortcuts()
        checkMenu()
        precondition(menu.items[0].keyEquivalent.isEmpty && preferences.shortcut(.openAir) == optionSpace)
        try preferences.set(secondary, for: .openAir)
        checkMenu(openTitle: "Open Air    " + secondary.displayString)
        try preferences.set(nil, for: .openAir)
        checkMenu()
        precondition(menu.items[0].keyEquivalent.isEmpty && driver.keys[clipKey] != nil)
        precondition(defaults.object(forKey: "menu.tools") as? [String] == oldTools)
    }

    func testDisabledShortcuts() throws {
        let defaults = MemoryDefaults()
        let (prefs, driver) = start(defaults)
        let dictionary = prefs.actions.first { $0.id == "df" }!
        let spelling = prefs.actions.first { $0.id == "sp" }!
        try prefs.set(secondary, for: dictionary)
        let old = driver.keys[secondary]!
        var calls = [String]()
        prefs.keys.onPress = { calls.append($0) }
        prefs.setCommandEnabled(false, for: dictionary.id)
        driver.onKey?(old)
        precondition(calls.isEmpty && driver.keys[secondary] == nil)
        precondition(prefs.shortcut(dictionary) == secondary && prefs.label(dictionary.id).isEmpty)
        try prefs.set(optionSpace, for: dictionary)
        precondition(driver.keys[optionSpace] == nil)
        try prefs.set(optionSpace, for: spelling)
        driver.press(optionSpace)
        precondition(calls == ["sp"])
        prefs.keys.stop()

        let (restored, keys) = start(defaults)
        precondition(!restored.isCommandEnabled(dictionary.id))
        precondition(restored.shortcut(dictionary) == optionSpace && restored.conflicts.isEmpty)
        restored.setCommandEnabled(true, for: dictionary.id)
        precondition(!restored.isCommandEnabled(dictionary.id))
        precondition(restored.conflicts.isEmpty && restored.settingsMessage?.contains(spelling.title) == true)
        try restored.set(nil, for: spelling)
        restored.setCommandEnabled(true, for: dictionary.id)
        precondition(restored.isCommandEnabled(dictionary.id) && restored.settingsMessage == nil)
        restored.keys.onPress = { calls.append($0) }
        keys.press(optionSpace)
        precondition(calls == ["sp", "df"] && restored.conflicts.isEmpty)
        restored.keys.stop()
    }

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
        restored.keys.stop()
        restoredDriver.occupied = secondary
        restored.registerShortcuts()
        precondition(restored.conflicts[clip.id] != nil)
        restoredDriver.occupied = nil
        do {
            try restored.set(secondary, for: open)
            preconditionFailure("A temporarily blocked shortcut is still assigned.")
        } catch HotkeyError.duplicate {}
        precondition(restored.shortcut(open) == optionSpace && restored.shortcut(clip) == secondary)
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
        // Keep an old conflict visible for editing without intercepting the local command.
        let saved = MemoryDefaults()
        let pin = Hotkey(keyCode: UInt16(kVK_ANSI_P), modifiers: .command)
        let clip = Hotkey(keyCode: UInt16(kVK_ANSI_C), modifiers: [.shift, .command])
        let data = try JSONEncoder().encode(["sleep": pin, "clip": clip])
        saved.set(data, forKey: "shortcuts")
        let (restored, driver) = start(saved)
        precondition(restored.conflicts["sleep"] != nil && restored.label("sleep").isEmpty)
        precondition(restored.shortcut(restored.actions.first { $0.id == "sleep" }!) == pin)
        precondition(driver.attempts == [clip] && restored.label("clip") == clip.displayString)
        precondition(saved.data(forKey: "shortcuts") == data)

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
