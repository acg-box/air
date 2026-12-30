import AppKit
import Carbon.HIToolbox

@MainActor func testSearchEditing(_ launcher: Launcher, board: NSPasteboard) {
    let panel = launcher.panel
    precondition(board.name != .general && launcher.preferences.pasteboard.name == board.name)

    // Use the actual panel and its field editor without activating Air or installing an Edit menu.
    func press(
        _ code: Int, _ chars: String, _ flags: NSEvent.ModifierFlags = .command, repeating: Bool = false
    ) {
        guard
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: chars,
                charactersIgnoringModifiers: chars, isARepeat: repeating, keyCode: UInt16(code))
        else { preconditionFailure("Missing editing event") }
        panel.sendEvent(event)
    }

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
