import AppKit

final class SearchField: NSTextField {
    static let cursorAnimationKey = "Air.cursor"
    private var cursor: SearchCursor?

    func resetCursor() {
        cursor?.stop()
        cursor = (currentEditor() as? NSTextView).map { SearchCursor(field: self, editor: $0) }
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
        guard let editor = note.object as? NSTextView, editor === field.currentEditor() else { return }
        update(editor)
    }

    private func update(_ editor: NSTextView) {
        let selection = editor.selectedRange()
        guard field.window?.isKeyWindow == true, selection.length == 0, !editor.hasMarkedText(),
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !NSWorkspace.shared.isVoiceOverEnabled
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
        guard previous.viewport == target.viewport, previous.location != target.location else {
            stop()
            return
        }
        guard previous.x != target.x else { return }

        // An interrupted glide must continue from the visible position.
        let moving = layer.animation(forKey: SearchField.cursorAnimationKey) != nil
        let start = moving ? layer.presentation()?.position.x ?? previous.x : previous.x
        let move = CABasicAnimation(keyPath: "position.x")
        move.isAdditive = true
        move.fromValue = start - target.x
        move.toValue = 0
        move.duration = abs(previous.x - target.x) <= 18 ? 0.045 : 0.09
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(move, forKey: SearchField.cursorAnimationKey)
    }
}
