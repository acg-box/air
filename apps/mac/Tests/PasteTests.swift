import AppKit

@MainActor private final class TestPasteTarget: PasteTarget {
    let name = "Test Editor"
    let board: NSPasteboard
    let field = NSTextView()
    var access = PasteAccess.selectedApps
    var state = PasteFocus.ready
    var waiting = 0
    var requests = 0
    var activations = 0
    var sent = [PasteAccess]()
    var beforeSend: (() -> Void)?
    var reply: PasteFailure?

    init(_ board: NSPasteboard) { self.board = board }

    func requestAccess() { requests += 1 }

    func reactivate() {
        activations += 1
        state = .ready
    }

    var focus: PasteFocus {
        if waiting > 0 {
            waiting -= 1
            return .waiting
        }
        return state
    }

    func send(
        _ access: PasteAccess, whileCurrent: @MainActor @Sendable () -> Bool
    ) async -> PasteFailure? {
        beforeSend?()
        guard whileCurrent() else { return .unavailable }
        sent.append(access)
        precondition(field.readSelection(from: board))
        return reply
    }
}

@MainActor private func testPreviewCopy(_ launcher: Launcher, board: NSPasteboard) {
    let panel = launcher.panel
    panel.contentView?.layoutSubtreeIfNeeded()
    guard let preview = panel.readingText, panel.makeFirstResponder(preview) else {
        preconditionFailure("Missing clipboard preview")
    }
    precondition(preview.string == "second item")
    preview.setSelectedRange(NSRange(location: 0, length: 6))
    let footer = launcher.footer(launcher.rows[0])
    guard let copy = footer.hints.first(where: { $0.title == "Copy" }) else { preconditionFailure() }
    precondition(copy.command == .copy)
    panel.prepareFooterAction()
    precondition(panel.makeFirstResponder(nil))
    footer.action(copy.command)
    precondition(launcher.shown && board.string(forType: .string) == "second")
}

@MainActor func testDirectPaste(_ launcher: Launcher, board: NSPasteboard) throws {
    guard let history = launcher.preferences.history else { preconditionFailure() }
    precondition(board.name != .general && ApplicationPasteTarget.capture(for: board) == nil)
    let target = TestPasteTarget(board)
    let notify = launcher.notify
    var notices = [Feedback]()
    launcher.notify = { notices.append($0) }
    defer {
        launcher.notify = notify
        launcher.shown = true
    }
    launcher.preferences.clipboardEnabled = true
    for text in ["first item", "second item"] {
        board.clearContents()
        precondition(board.setString(text, forType: .string))
        history.poll()
    }
    func present(_ destination: (any PasteTarget)?) {
        launcher.shown = true
        launcher.previousApp = destination
        launcher.enter("clip item")
        precondition(launcher.rows.count == 2)
    }
    func hints() -> [Hint] { launcher.footer(launcher.rows[0]).hints }
    func click(_ index: Int = 0) {
        launcher.panel.results.open(index, generation: launcher.panel.results.generation, reveal: false)
        precondition(!launcher.shown && launcher.previousApp == nil)
    }
    target.access = .unavailable
    present(target)
    precondition(hints().suffix(2).map(\.title) == ["Copy", "Allow Paste…"])
    precondition(hints().suffix(2).map(\.key) == ["⌘C", "↩"])
    precondition(target.requests == 0)
    click(1)
    precondition(target.requests == 1 && target.sent.isEmpty)
    precondition(board.string(forType: .string) == "first item")
    precondition(notices == [.pastePermission(target.name)])
    notices.removeAll()
    present(target)
    launcher.execute(.copy)
    precondition(!launcher.shown && board.string(forType: .string) == "second item")
    launcher.preferences.directPasteEnabled = false
    present(target)
    precondition(hints().last?.key == "↩" && hints().last?.title == "Copy")
    testPreviewCopy(launcher, board: board)
    click()
    precondition(board.string(forType: .string) == "second item")
    launcher.preferences.directPasteEnabled = true
    present(nil)
    precondition(hints().last?.key == "↩" && hints().last?.title == "Copy")
    testPreviewCopy(launcher, board: board)
    click()
    precondition(board.string(forType: .string) == "second item")
    precondition(target.requests == 1 && target.sent.isEmpty && notices.isEmpty)

    target.access = .selectedApps
    target.waiting = 3
    target.state = .air
    target.field.string = "Before  after"
    target.field.setSelectedRange(NSRange(location: 7, length: 0))
    present(target)
    precondition(hints().last?.title == "Paste")
    click(1)
    waitFor { target.sent.count == 1 }
    precondition(target.activations == 1 && target.field.string == "Before first item after")
    precondition(board.string(forType: .string) == "first item")
    target.access = .keyboard
    target.field.setSelectedRange(NSRange(location: 7, length: 10))
    present(target)
    let enter = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: launcher.panel.windowNumber, context: nil,
        characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
    precondition(launcher.handle(enter))
    waitFor { target.sent.count == 2 }
    precondition(target.field.string == "Before second item after")
    precondition(board.string(forType: .string) == "second item")
    precondition(target.field.readSelection(from: board))
    precondition(target.field.string == "Before second itemsecond item after")
    precondition(target.sent == [.selectedApps, .keyboard] && notices.isEmpty)

    // A different app, permission change, or newer copy must win during a handoff.
    target.access = .selectedApps
    present(target)
    click()
    target.state = .lost
    waitFor { notices.count == 1 }
    target.state = .ready
    present(target)
    click()
    target.access = .unavailable
    waitFor { notices.count == 2 }
    target.access = .selectedApps
    present(target)
    target.beforeSend = { target.state = .lost }
    click()
    waitFor { notices.count == 3 }
    target.beforeSend = nil
    target.state = .ready
    present(target)
    click()
    board.clearContents()
    precondition(board.setString("new owner", forType: .string))
    RunLoop.main.run(until: .now.addingTimeInterval(0.07))
    precondition(board.string(forType: .string) == "new owner")
    present(target)
    click()
    history.cancelPaste()
    RunLoop.main.run(until: .now.addingTimeInterval(0.07))
    let lost = Feedback.pasteFailure(.lostFocus)
    precondition(target.sent.count == 2 && notices == [lost, .pastePermission(target.name), lost])
    target.reply = .unconfirmed
    present(target)
    click()
    waitFor { notices.last == .pasteFailure(.unconfirmed) }
    precondition(target.sent.count == 3 && notices.count == 4)
    try history.clear()
}
