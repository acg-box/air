import AppKit

final class SearchField: NSTextField {
    static let cursorAnimationKey = "Air.cursor"
    private var cursor: SearchCursor?
    fileprivate var isCompleting = false

    func resetCursor() {
        cursor?.stop()
        cursor = (currentEditor() as? NSTextView).map { SearchCursor(field: self, editor: $0) }
    }

    func replaceForCompletion(_ value: String) -> Bool {
        guard let editor = currentEditor() as? NSTextView, editor.isEditable, !editor.hasMarkedText(),
            !isCompleting
        else { return false }
        if cursor == nil { resetCursor() }

        // A replacement can send intermediate selection changes before AppKit scrolls to the end.
        let start = cursor?.visibleX
        isCompleting = true
        defer { isCompleting = false }
        let old = editor.string
        if old != value {
            let range = NSRange(location: 0, length: old.utf16.count)
            editor.breakUndoCoalescing()
            guard editor.performValidatedReplacement(in: range, with: NSAttributedString(string: value))
            else { return false }
            editor.breakUndoCoalescing()
        }
        let end = NSRange(location: editor.string.utf16.count, length: 0)
        if editor.selectedRange() != end { editor.setSelectedRange(end) }
        editor.scrollRangeToVisible(end)
        layoutSubtreeIfNeeded()
        cursor?.update(editor, from: start)
        return true
    }

    var insertionIndicator: NSTextInsertionIndicator? {
        func find(in view: NSView) -> NSTextInsertionIndicator? {
            if let indicator = view as? NSTextInsertionIndicator { return indicator }
            for child in view.subviews {
                if let indicator = find(in: child) { return indicator }
            }
            return nil
        }
        return find(in: self)
    }
}

// AppKit owns the caret, including blinking, selection, and input methods.
// Animate only its on-screen offset. Text and the actual insertion point move immediately.
@MainActor private final class SearchCursor: NSObject {
    private unowned let field: SearchField
    private weak var indicator: NSTextInsertionIndicator?
    private var previous: (location: Int, x: CGFloat, viewport: NSRect)?

    init(field: SearchField, editor: NSTextView) {
        self.field = field
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification,
            object: editor)
        NotificationCenter.default.addObserver(
            self, selector: #selector(stop), name: NSText.didEndEditingNotification, object: editor)
        update(editor)
    }

    @objc func stop(_ notification: Notification? = nil) {
        indicator?.layer?.removeAnimation(forKey: SearchField.cursorAnimationKey)
        previous = nil
    }

    @objc private func selectionChanged(_ note: Notification) {
        guard !field.isCompleting, let editor = note.object as? NSTextView, editor === field.currentEditor()
        else { return }
        update(editor)
    }

    // A second edit can arrive while the previous glide is still in flight.
    var visibleX: CGFloat? {
        guard let previous, let layer = indicator?.layer else { return nil }
        guard layer.animation(forKey: SearchField.cursorAnimationKey) != nil else { return previous.x }
        return layer.presentation()?.position.x ?? previous.x
    }

    func update(_ editor: NSTextView, from completionX: CGFloat? = nil) {
        let selection = editor.selectedRange()
        guard field.window?.isKeyWindow == true, selection.length == 0, !editor.hasMarkedText(),
            LauncherMotion.allowed
        else {
            stop()
            return
        }
        if indicator?.isDescendant(of: field) != true {
            previous = nil
            indicator = field.insertionIndicator
        }
        guard let indicator, !indicator.isHidden, let layer = indicator.layer,
            field.bounds.contains(indicator.convert(NSPoint.zero, to: field))
        else {
            stop()
            return
        }

        let target = (location: selection.location, x: layer.position.x, viewport: editor.visibleRect)
        defer { previous = target }
        guard let previous, previous != target else { return }
        // A completion can change the text width without changing its UTF-16 length.
        guard previous.viewport == target.viewport, previous.location != target.location || completionX != nil
        else {
            stop()
            return
        }
        guard previous.x != target.x else { return }

        let start = completionX ?? visibleX ?? previous.x
        let move = CABasicAnimation(keyPath: "position.x")
        move.isAdditive = true
        move.fromValue = start - target.x
        move.toValue = 0
        move.duration = abs(previous.x - target.x) <= 18 ? 0.045 : 0.09
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        DisplayCadence.apply(move, in: field.window)
        layer.add(move, forKey: SearchField.cursorAnimationKey)
    }
}
