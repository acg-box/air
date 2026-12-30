import AppKit

@MainActor func testFeedback() {
    precondition(PasteMenu.Failure.from(.success) == nil)
    precondition(PasteMenu.Failure.from(.cannotComplete) == .unconfirmed)
    precondition(PasteMenu.Failure.from(.actionUnsupported) == .unavailable)
    precondition(Feedback.afterRestore(.pasting, requestedPaste: true) == nil)
    precondition(Feedback.afterRestore(.needsPermission, requestedPaste: true) == .manualPaste)
    precondition(Feedback.afterRestore(.copied, requestedPaste: true) == .manualPaste)
    precondition(Feedback.afterRestore(.copied, requestedPaste: false) == nil)
    precondition(Feedback.afterRestore(.needsPermission, requestedPaste: false) == nil)
    let screen = NSRect(x: 40, y: 50, width: 1_024, height: 768)
    let manual = Feedback.manualPaste.panel(in: screen)
    precondition(manual.ignoresMouseEvents && manual.styleMask.contains(.nonactivatingPanel))
    precondition((28...36).contains(manual.frame.height) && manual.frame.width < 230)
    precondition(abs(manual.frame.midX - screen.midX) <= 1)
    let problem = Feedback.error(
        "The selected audio device is no longer available. Connect it again or choose another device in Air Settings."
    ).panel(in: screen)
    precondition((44...125).contains(problem.frame.height) && problem.frame.width <= 368)
}
