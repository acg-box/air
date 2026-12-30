import AppKit

@MainActor func testFeedback() {
    precondition(PasteFailure.from(.success) == nil)
    precondition(PasteFailure.from(.cannotComplete) == .unconfirmed)
    precondition(PasteFailure.from(.actionUnsupported) == .unavailable)
    precondition(Feedback.pasteFailure(.unavailable) == .manualPaste)
    precondition(Feedback.pasteFailure(.unconfirmed) != .manualPaste)
    precondition(Feedback.pasteFailure(.lostFocus) != .manualPaste)
    precondition(Feedback.pasteFailure(.permission("Notes")) == .pastePermission("Notes"))
    let denied = Feedback.pastePermission("Notes").announcement
    precondition(
        denied.contains("⌘V") && denied.contains("Notes") && denied.contains("Settings → Permissions"))
    precondition(Feedback.automationPermission(.finder).announcement.contains("Settings → Permissions"))
    precondition(PasteAccess.unavailable.guidance.contains("⌘V"))
    if #available(macOS 27.3, *) {
        precondition(PasteAccess.unavailable.guide.contains("System & App Protection Override"))
    } else {
        precondition(PasteAccess.unavailable.guide.contains(PasteAccess.paneName))
        precondition(!PasteAccess.unavailable.guide.contains("destination app"))
    }
    let screen = NSRect(x: 40, y: 50, width: 1_024, height: 768)
    let permission = Feedback.pastePermission("Notes").panel(in: screen)
    precondition(!permission.ignoresMouseEvents && permission.styleMask.contains(.nonactivatingPanel))
    precondition((28...54).contains(permission.frame.height) && permission.frame.width <= 368)
    let manual = Feedback.manualPaste.panel(in: screen)
    precondition(manual.ignoresMouseEvents && manual.styleMask.contains(.nonactivatingPanel))
    precondition((28...36).contains(manual.frame.height) && manual.frame.width < 230)
    precondition(abs(manual.frame.midX - screen.midX) <= 1)
    let problem = Feedback.error(
        "The selected audio device is no longer available. Connect it again or choose another device in Air Settings."
    ).panel(in: screen)
    precondition((44...125).contains(problem.frame.height) && problem.frame.width <= 368)
}
