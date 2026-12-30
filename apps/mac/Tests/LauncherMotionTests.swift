import AppKit

@MainActor func testResultViewport(_ panel: Panel, expanded: CGRect) {
    let end = panel.frame
    let viewport = panel.results.view.frame
    precondition(viewport.height == air_row_height())
    let path = PanelResize.Path(from: expanded, to: end)
    for t in [0.0, 0.3, 0.6, 1.0] {
        let rect = path.frame(at: t)
        panel.setFrame(rect, display: false)
        panel.contentView?.layoutSubtreeIfNeeded()
        precondition(panel.frame == rect && panel.results.view.frame == viewport)
    }
}

@MainActor func testLauncherMotion() {
    let list = NSRect(x: 100, y: 100, width: 560, height: 305)
    let calculator = NSRect(x: 100, y: 285, width: 560, height: 120)
    let path = PanelResize.Path(from: list, to: calculator)
    precondition(path.frame(at: -0.1) == list && path.frame(at: 1.1) == calculator)
    var previous = list
    for step in 1...20 {
        let rect = path.frame(at: Double(step) / 20)
        precondition(rect.maxY == list.maxY && rect.minX == list.minX && rect.width == list.width)
        precondition((calculator.height...previous.height).contains(rect.height))
        previous = rect
    }
    let interrupted = path.frame(at: 0.35)
    precondition(interrupted != list && interrupted != calculator)
    let next = PanelResize.Path(from: interrupted, to: list)
    precondition(next.frame(at: 0) == interrupted && next.frame(at: 1) == list)
    let midway = next.frame(at: 0.4)
    precondition(midway.maxY == list.maxY && midway.midX == list.midX)
    precondition(midway.height > interrupted.height && midway.height < list.height)
    let clipboard = NSRect(x: 0, y: 69, width: 760, height: 336)
    // A centered split pane or a custom position at the bottom of a screen
    // can move the row under a stationary pointer. Place it in a single step.
    for target in [clipboard, list.offsetBy(dx: 0, dy: 36)] {
        let shifted = PanelResize.Path(from: calculator, to: target)
        precondition(!shifted.keepsRowsInPlace && shifted.frame(at: 0.4) == target)
    }

    // Simulate visibility for Core Animation without showing a window.
    final class TestWindow: NSPanel {
        override var isVisible: Bool { true }
    }
    let panel = TestWindow(
        contentRect: list, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let field = SearchField(frame: NSRect(x: 44, y: 12, width: 472, height: 26))
    field.wantsLayer = true
    panel.contentView?.addSubview(field)
    LauncherMotion.reveal(field)
    let reveal = field.layer?.animation(forKey: LauncherMotion.revealKey)
    precondition((reveal != nil) == LauncherMotion.allowed && field.alphaValue == 1)
    for style: CompletionMotion in [.answer, .expression, .suggestion] {
        field.showCompletion(style)
        let group = field.layer?.animation(forKey: SearchField.completionAnimationKey) as? CAAnimationGroup
        precondition((group != nil) == LauncherMotion.allowed)
        if let group {
            precondition(group.animations?.allSatisfy { $0.duration == group.duration } == true)
            let move = group.animations?.first as? CABasicAnimation
            precondition(move?.keyPath == "position.y" && move?.isAdditive == true)
            precondition((move?.fromValue as? NSNumber)?.doubleValue == style.rise)
            precondition(group.duration <= 0.15 && field.frame.minY == 12)
        }
        field.cancelCompletionMotion()
        precondition(field.layer?.animation(forKey: SearchField.completionAnimationKey) == nil)
    }
}
