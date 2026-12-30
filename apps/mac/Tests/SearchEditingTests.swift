import AppKit
import Carbon.HIToolbox

@MainActor func testSearchEditing(_ launcher: Launcher, board: NSPasteboard) {
    let fixture = EditingFixture(launcher: launcher)
    fixture.testCompletions(on: board)
    fixture.testTextEditing(on: board)
    fixture.testCopyActions(on: board)
    fixture.testMissingFinderTarget()
    fixture.testLaunchLearning()
    fixture.testWindowCommands()
}

@MainActor private struct EditingFixture {
    let launcher: Launcher
    var panel: Panel { launcher.panel }

    // Use the actual panel and its field editor without activating Air or installing an Edit menu.
    func key(
        _ code: Int, _ chars: String, _ flags: NSEvent.ModifierFlags = .command, repeating: Bool = false,
        unmodified: String? = nil
    ) -> NSEvent {
        guard
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: chars,
                charactersIgnoringModifiers: unmodified ?? chars, isARepeat: repeating, keyCode: UInt16(code))
        else { preconditionFailure("Missing editing event") }
        return event
    }

    func press(
        _ code: Int, _ chars: String, _ flags: NSEvent.ModifierFlags = .command, repeating: Bool = false
    ) {
        panel.sendEvent(key(code, chars, flags, repeating: repeating))
    }

    func testCompletions(on board: NSPasteboard) {
        precondition(board.name != .general)
        let unchanged = board.changeCount
        launcher.enter("21*2")
        guard let editor = panel.search.currentEditor() as? NSTextView, let undo = editor.undoManager else {
            preconditionFailure("Missing search editor")
        }
        undo.removeAllActions()
        let revision = launcher.editNumber
        press(kVK_Tab, "\t", [])
        precondition(editor === panel.search.currentEditor() && editor.string == "=42")
        precondition(editor.selectedRange() == NSRange(location: 3, length: 0))
        precondition(launcher.editNumber == revision + 1 && launcher.query.value == "42")
        let generation = panel.results.generation
        editor.moveToBeginningOfLine(nil)
        press(kVK_Tab, "\t", [])
        precondition(editor.selectedRange().location == 3 && launcher.editNumber == revision + 1)
        precondition(panel.results.generation == generation)
        press(kVK_ANSI_Z, "z")
        precondition(editor.string == "21*2" && launcher.query.value == "42" && !undo.canUndo)
        press(kVK_ANSI_Z, "Z", [.command, .shift])
        precondition(editor.string == "=42" && launcher.query.value == "42")
        editor.insertText("+1", replacementRange: editor.selectedRange())
        precondition(editor.string == "=42+1" && launcher.query.value == "43")

        launcher.enter("1/3")
        undo.removeAllActions()
        precondition(panel.makeFirstResponder(nil))
        launcher.footer(launcher.rows[0]).action(.complete)
        precondition(editor.string == "=(1/3)")
        press(kVK_ANSI_Z, "z")
        precondition(editor.string == "1/3" && !undo.canUndo)
        press(kVK_ANSI_Z, "Z", [.command, .shift])
        editor.insertText("*3-1", replacementRange: editor.selectedRange())
        precondition(launcher.query.value == "0")
        launcher.enter("255 to hex")
        for expected in ["=0xff", "=255", "=255"] {
            press(kVK_Tab, "\t", [])
            precondition(editor.string == expected && launcher.query.value == "255")
        }
        let bar = launcher.footer(launcher.rows[0])
        precondition(bar.actionsEnabled)
        for unfinished in ["=1/0", "23*"] {
            launcher.enter(unfinished)
            let disabled = launcher.footer(launcher.rows[0])
            precondition(!disabled.actionsEnabled && disabled.hints == bar.hints)
            let revision = launcher.editNumber
            press(kVK_Tab, "\t", [])
            press(kVK_Return, "\r", [])
            precondition(editor.string == unfinished && launcher.editNumber == revision)
        }
        launcher.enter("２１＊２")
        press(kVK_Tab, "\t", [], repeating: true)
        precondition(editor.string == "２１＊２")
        press(kVK_Tab, "\t", [])
        precondition(editor.string == "=42")
        editor.setMarkedText(
            "拼", selectedRange: NSRange(location: 1, length: 0), replacementRange: editor.selectedRange())
        precondition(!launcher.handle(key(kVK_Tab, "\t", [])))
        launcher.execute(.complete)
        precondition(editor.hasMarkedText() && editor.string == "=42拼" && board.changeCount == unchanged)
        editor.unmarkText()
        undo.removeAllActions()
        launcher.enter("clip =no-match")
        let empty = launcher.footer(launcher.rows[0])
        precondition(launcher.query.scope == "clipboard" && !empty.hints.contains { $0.command == .complete })
        launcher.enter("")
    }

    func testTextEditing(on board: NSPasteboard) {
        precondition(board.name != .general && launcher.preferences.pasteboard.name == board.name)
        launcher.enter("café 🍐")
        guard let editor = panel.search.currentEditor() as? NSTextView else {
            preconditionFailure("Missing search editor")
        }
        press(kVK_ANSI_A, "a")
        precondition(panel.selectedText == "café 🍐")
        press(kVK_ANSI_C, "c")
        precondition(launcher.shown && board.string(forType: .string) == "café 🍐")
        board.clearContents()
        press(kVK_ANSI_X, "x")
        precondition(board.string(forType: .string) == "café 🍐" && editor.string.isEmpty)
        press(kVK_ANSI_V, "v")
        precondition(editor.string == "café 🍐" && launcher.query.term == "café 🍐")

        launcher.enter("3+4")
        board.clearContents()
        precondition(board.setString("20+22", forType: .string))
        press(kVK_ANSI_X, "x")
        precondition(board.string(forType: .string) == "20+22" && editor.string == "3+4")
        press(kVK_ANSI_A, "a")
        press(kVK_ANSI_V, "v")
        precondition(launcher.query.value == "42")
        press(kVK_ANSI_Z, "z")
        precondition(editor.string == "3+4" && launcher.query.value == "7")
        press(kVK_ANSI_Z, "Z", [.command, .shift])
        precondition(editor.string == "20+22" && launcher.query.value == "42")
        press(kVK_ANSI_C, "c")
        precondition(!launcher.shown && board.string(forType: .string) == "42")
        launcher.shown = true
        launcher.enter("")
        press(kVK_ANSI_Z, "z")
        precondition(panel.search.stringValue.isEmpty)

        launcher.enter("one two three")
        press(kVK_ANSI_A, "a", .control)
        precondition(editor.selectedRange() == NSRange(location: 0, length: 0))
        press(kVK_ANSI_E, "e", .control)
        precondition(editor.selectedRange() == NSRange(location: 13, length: 0))
        press(kVK_LeftArrow, "\u{f702}", [.option, .shift])
        precondition(panel.selectedText == "three")
        press(kVK_LeftArrow, "\u{f702}", .command)
        press(kVK_RightArrow, "\u{f703}", .option)
        press(kVK_RightArrow, "\u{f703}", .option, repeating: true)
        precondition(editor.selectedRange() == NSRange(location: 7, length: 0))
        press(kVK_ANSI_K, "k", .control)
        precondition(editor.string == "one two")
        press(kVK_Delete, "\u{7f}", .option, repeating: true)
        precondition(editor.string == "one ")
        press(kVK_Delete, "\u{7f}")
        precondition(editor.string.isEmpty && launcher.query.term.isEmpty)
        press(kVK_ANSI_N, "n", .control)
        precondition(launcher.selected == 1)
        press(kVK_ANSI_P, "p", .control)
        precondition(launcher.selected == 0)
        editor.setMarkedText(
            "拼", selectedRange: NSRange(location: 1, length: 0), replacementRange: editor.selectedRange())
        precondition(panel.isComposing && launcher.query.term.isEmpty)
        press(kVK_DownArrow, "\u{f701}", [])
        precondition(launcher.selected == 0)
        editor.unmarkText()

        // The first Undo restores the deleted item. The next one restores the search.
        guard let history = launcher.preferences.history else { preconditionFailure("Missing test history") }
        precondition(history.count == 0 && !history.isRunning)
        history.start()
        defer { history.stop() }
        launcher.enter("clip ")
        board.clearContents()
        precondition(board.setString("test query", forType: .string))
        press(kVK_ANSI_V, "v")
        precondition(launcher.rows.first?.title == "test query")
        press(kVK_Delete, "\u{7f}")
        press(kVK_Delete, "\u{7f}", repeating: true)
        // A second physical press after the last match must preserve Undo.
        press(kVK_Delete, "\u{7f}")
        precondition(history.count == 0 && history.canUndoDelete && editor.string == "clip test query")
        press(kVK_ANSI_Z, "z")
        precondition(history.count == 1 && !history.canUndoDelete && editor.string == "clip test query")
        press(kVK_ANSI_Z, "z")
        precondition(editor.string == "clip " && launcher.query.term.isEmpty)
        press(kVK_ANSI_A, "a")
        press(kVK_Delete, "\u{7f}")
        precondition(history.count == 1 && editor.string.isEmpty)
        launcher.enter("clip ")
        press(kVK_Delete, "\u{7f}")
        launcher.enter("")
        precondition(history.count == 0 && !history.canUndoDelete)

    }

    func testCopyActions(on board: NSPasteboard) {
        // Command can switch the active keyboard layout, including on a nonactivating panel.
        launcher.enter("1+2")
        panel.sendEvent(key(kVK_ANSI_C, "c", unmodified: "j"))
        precondition(!launcher.shown && board.string(forType: .string) == "3")
        launcher.shown = true
        launcher.enter("2+2")
        press(kVK_ANSI_1, "１")
        precondition(!launcher.shown && board.string(forType: .string) == "4")

        launcher.shown = true
        launcher.enter("sample")
        launcher.query = .parse("define sample")
        let item = ResultItem(
            id: "define", title: "sample", icon: .symbol("book"), action: .dictionary("sample"),
            preview: "A selected passage.")
        launcher.setRows([item])
        panel.contentView?.layoutSubtreeIfNeeded()
        guard let preview = panel.readingText, panel.makeFirstResponder(preview) else {
            preconditionFailure("Missing dictionary preview")
        }
        preview.setSelectedRange(NSRange(location: 2, length: 8))
        let footer = launcher.footer(item)
        precondition(footer.hints.first?.command == .copy)
        panel.prepareFooterAction()
        precondition(panel.makeFirstResponder(nil))
        footer.action(.copy)
        precondition(launcher.shown && board.string(forType: .string) == "selected")
        board.clearContents()
        precondition(panel.makeFirstResponder(preview))
        preview.setSelectedRange(NSRange(location: 2, length: 8))
        press(kVK_ANSI_C, "c")
        precondition(launcher.shown && board.string(forType: .string) == "selected")
        panel.prepareFooterAction()
        var next = item
        next.preview = "The next definition."
        precondition(panel.footerTargetIsCurrent)
        launcher.setRows([next])
        precondition(!panel.footerTargetIsCurrent)
        launcher.footer(next).action(.copy)
        precondition(!launcher.shown && board.string(forType: .string) == next.preview)
        launcher.shown = true
        launcher.enter("")
    }

    func testMissingFinderTarget() {
        let previous = launcher.notify
        defer { launcher.notify = previous }
        var failures = [String]()
        launcher.notify = { if case .error(let message) = $0 { failures.append(message) } }
        let missing = URL.temporaryDirectory.appending(path: "AirMissing-\(UUID()).app")
        let app = CatalogApp(
            id: "missing", name: "Missing", aliases: [], url: missing, bundleID: nil, isRunning: false)
        launcher.enter("missing")
        launcher.setRows([
            ResultItem(id: "app", title: "App", icon: .file(missing), action: .launch(app)),
            ResultItem(
                id: "file", title: "File", icon: .file(missing), action: .file(missing, reveal: false)),
            ResultItem(id: "find", title: "Find", icon: .file(missing), action: .file(missing, reveal: true)),
        ])
        press(kVK_Return, "\r")
        launcher.activateRow(1, operation: .reveal)
        launcher.activateRow(2)
        precondition(failures.count == 3 && failures.allSatisfy { $0.contains("⌘R") })
        precondition(launcher.shown && launcher.selected == 2 && panel.search.stringValue == "missing")
        launcher.enter(missing.path + "/child")
        waitFor { launcher.rows.first?.title == "Can’t read this folder" }
        precondition(launcher.rows.first?.detail == "Check the path and folder permissions.")
        let revision = launcher.editNumber
        launcher.activateRow(0)
        precondition(launcher.editNumber > revision && panel.search.stringValue == missing.path + "/child")
        waitFor { launcher.rows.first?.id == "fileRetry" }
        let retry = launcher.editNumber
        press(kVK_Tab, "\t", [])
        precondition(launcher.editNumber == retry + 1)
        waitFor { launcher.rows.first?.id == "fileRetry" }
        precondition(launcher.footer(launcher.rows[0]).status == "Files")
    }

    func testLaunchLearning() {
        let defaults = launcher.preferences.defaults
        let saved = defaults.data(forKey: "learning")
        let previous = launcher.notify
        defer {
            defaults.set(saved, forKey: "learning")
            launcher.notify = previous
            launcher.index()
            launcher.shown = true
            launcher.enter("")
        }
        let app = CatalogApp(
            id: "test", name: "Test Launch", aliases: [], url: URL.temporaryDirectory,
            bundleID: "test.launch", isRunning: false)
        launcher.commands.update([app])
        let item = launcher.commands.results(for: .parse(app.name))[0]
        var feedback: Feedback?
        launcher.notify = { feedback = $0 }
        launcher.perform(remembering: item) { throw MacActionFailure("Test failure") }
        waitFor { feedback == .error("Test failure") }
        precondition(defaults.data(forKey: "learning") == saved)
        launcher.perform(remembering: item) {}
        waitFor { defaults.data(forKey: "learning") != saved }
        launcher.commands.update([app])
        precondition(launcher.commands.results(for: .parse("")).first?.id == item.id)
    }

    func testWindowCommands() {
        guard let editor = panel.search.currentEditor() as? NSTextView else {
            preconditionFailure("Missing search editor")
        }
        let previousSettings = launcher.openSettings
        let previousQuit = launcher.quit
        defer {
            launcher.openSettings = previousSettings
            launcher.quit = previousQuit
        }
        var quits = 0
        launcher.quit = { quits += 1 }
        precondition(!launcher.handle(key(kVK_ANSI_Q, "Q", [.command, .shift])))
        precondition(!launcher.handle(key(kVK_ANSI_Q, "a", [.command, .option])))
        press(kVK_ANSI_Q, "q", repeating: true)
        precondition(quits == 0)
        press(kVK_ANSI_Q, "q")
        precondition(quits == 1)
        var settings: [SettingsTab] = []
        launcher.openSettings = { settings.append($0) }
        // Physical W and comma can produce different characters on other layouts.
        precondition(!launcher.handle(key(kVK_ANSI_W, "b")))
        precondition(!launcher.handle(key(kVK_ANSI_Comma, ";")))
        precondition(!launcher.handle(key(kVK_ANSI_W, "W", [.command, .shift])))
        precondition(!launcher.handle(key(kVK_ANSI_Comma, ",", [.command, .option])))
        press(kVK_ANSI_Comma, "，", repeating: true)
        precondition(settings.isEmpty && launcher.shown)

        // Some keyboard layouts change the character when Command is held.
        panel.sendEvent(key(kVK_ANSI_W, "w", unmodified: ","))
        precondition(!launcher.shown && settings.isEmpty)
        launcher.shown = true
        launcher.enter("")
        panel.sendEvent(key(kVK_ANSI_Comma, ",", unmodified: "w"))
        precondition(!launcher.shown && settings == [.general])
        settings.removeAll()
        launcher.shown = true
        launcher.enter("clip ")
        editor.setMarkedText(
            "拼", selectedRange: NSRange(location: 1, length: 0), replacementRange: editor.selectedRange())
        precondition(panel.isComposing)
        press(kVK_ANSI_Q, "ｑ")
        precondition(quits == 2)
        press(kVK_ANSI_Comma, "，")
        precondition(settings == [.clipboard] && !launcher.shown)
        precondition(!launcher.handle(key(kVK_ANSI_W, "w")))
        precondition(!launcher.handle(key(kVK_ANSI_Q, "q")))
        launcher.shown = true
        launcher.enter("")
        panel.sendEvent(key(kVK_ANSI_Comma, "", unmodified: ","))
        precondition(settings == [.clipboard, .general] && !launcher.shown)

        // A keyboard layout can put comma elsewhere. Use its actual code for an empty IME event.
        if let code = (0...50).first(where: { key($0, "").characters(byApplyingModifiers: .command) == "," })
        {
            launcher.shown = true
            launcher.enter("")
            press(code, "")
            precondition(settings.count == 3 && !launcher.shown)
        }

        launcher.shown = true
        launcher.enter("")
        launcher.ask(.note("Test"), operation: .run, title: "Confirm", detail: "")
        press(kVK_ANSI_W, "w")
        precondition(!launcher.shown && launcher.confirmation == nil)
        launcher.shown = true
        launcher.enter("")
        let preview = NSTextView()
        preview.isEditable = false
        panel.contentView?.addSubview(preview)
        precondition(panel.makeFirstResponder(preview))
        press(kVK_ANSI_W, "w")
        precondition(!launcher.shown)
        preview.removeFromSuperview()
        launcher.shown = true
        launcher.enter("")
    }

}
