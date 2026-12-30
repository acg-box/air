import AppKit

@MainActor func testSearchCursor() {
    // Exercise the real field editor without ordering the panel on screen.
    final class TestPanel: NSPanel {
        override var isKeyWindow: Bool { true }
    }
    final class EditingDelegate: NSObject, NSTextFieldDelegate {
        var accepts = false
        var changes = 0
        func control(_ control: NSControl, textShouldBeginEditing fieldEditor: NSText) -> Bool { accepts }
        func controlTextDidChange(_ obj: Notification) { changes += 1 }
    }
    let frame = NSRect(x: 0, y: 0, width: 240, height: 26)
    let panel = TestPanel(
        contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let field = SearchField(frame: frame)
    field.isBordered = false
    field.usesSingleLineMode = true
    field.cell?.isScrollable = true
    field.font = .systemFont(ofSize: 18)
    panel.contentView?.wantsLayer = true
    panel.contentView?.addSubview(field)

    func focus(_ value: String) -> NSTextView {
        field.stringValue = value
        precondition(panel.makeFirstResponder(field))
        guard let editor = field.currentEditor() as? NSTextView else { preconditionFailure() }
        editor.setSelectedRange(NSRange(location: value.utf16.count, length: 0))
        field.resetCursor()
        return editor
    }
    func motion() -> CABasicAnimation? {
        field.insertionIndicator?.layer?.animation(forKey: SearchField.cursorAnimationKey)
            as? CABasicAnimation
    }

    let animate =
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !NSWorkspace.shared.isVoiceOverEnabled
    let editor = focus("")
    precondition(motion() == nil)
    editor.insertText("a", replacementRange: editor.selectedRange())
    precondition(editor.string == "a" && editor.selectedRange() == NSRange(location: 1, length: 0))
    precondition((motion() != nil) == animate)
    if let move = motion() {
        precondition(move.isAdditive && move.keyPath == "position.x")
        precondition(move.preferredFrameRateRange == DisplayCadence.range(for: panel))
        precondition(abs((move.fromValue as? NSNumber)?.doubleValue ?? 0) > 0)
    }
    editor.selectAll(nil)
    precondition(motion() == nil)
    editor.setMarkedText(
        "ha", selectedRange: NSRange(location: 2, length: 0), replacementRange: editor.selectedRange())
    precondition(editor.hasMarkedText() && motion() == nil)
    let marked = editor.markedRange()
    let composing = editor.string
    precondition(!field.replaceForCompletion("=2"))
    precondition(editor.string == composing && editor.markedRange() == marked)
    editor.unmarkText()

    let next = focus("search")
    precondition(motion() == nil)
    next.moveToBeginningOfLine(nil)
    precondition(next.selectedRange().location == 0 && (motion() != nil) == animate)
    next.moveToEndOfLine(nil)
    precondition(next.selectedRange().location == 6 && (motion() != nil) == animate)
    next.insertText(String(repeating: "a", count: 100), replacementRange: next.selectedRange())
    precondition(motion() == nil)
    next.moveToBeginningOfLine(nil)
    precondition(motion() == nil)

    // A replacement can move the caret without changing the length of the text.
    let completed = focus("WWW")
    guard let undo = completed.undoManager else { preconditionFailure() }
    undo.removeAllActions()
    let delegate = EditingDelegate()
    field.delegate = delegate
    precondition(!field.replaceForCompletion("iii"))
    precondition(completed.string == "WWW" && delegate.changes == 0 && !undo.canUndo)
    delegate.accepts = true
    let start = field.insertionIndicator?.layer?.position.x
    precondition(field.replaceForCompletion("iii") && delegate.changes == 1)
    field.delegate = nil
    precondition(completed === field.currentEditor() && completed.string == "iii")
    precondition((motion() != nil) == animate)
    if let move = motion(), let start, let target = field.insertionIndicator?.layer?.position.x {
        precondition(move.preferredFrameRateRange == DisplayCadence.range(for: panel))
        let offset = (move.fromValue as? NSNumber)?.doubleValue ?? 0
        precondition(abs(target + offset - start) < 0.01)
    }
    undo.undo()
    precondition(completed.string == "WWW" && !undo.canUndo)
    undo.redo()
    precondition(completed.string == "iii")
    undo.removeAllActions()
    precondition(field.replaceForCompletion("iii") && !undo.canUndo)

    let expression = focus("1/3")
    precondition(field.replaceForCompletion("=(1/3)"))
    expression.insertText("*3", replacementRange: expression.selectedRange())
    precondition(expression.string == "=(1/3)*3")
    expression.selectAll(nil)
    let path = "find /文件/🍐"
    precondition(field.replaceForCompletion(path) && motion() == nil)
    precondition(expression.selectedRange() == NSRange(location: path.utf16.count, length: 0))
    let origin = expression.visibleRect.minX
    precondition(field.replaceForCompletion(path + String(repeating: "/folder", count: 20)))
    precondition(expression.visibleRect.minX > origin && motion() == nil)
    precondition(field.replaceForCompletion("=2"))
    precondition(expression.visibleRect.minX == origin && motion() == nil)

    let last = focus("abc")
    last.moveToBeginningOfLine(nil)
    let layer = field.insertionIndicator?.layer
    panel.makeFirstResponder(nil)
    precondition(!field.replaceForCompletion("no editor"))
    precondition(layer?.animation(forKey: SearchField.cursorAnimationKey) == nil)
}
