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
    precondition(DisplayCadence.range(for: nil) == .default)
    for peak in [-1, 0] {
        precondition(DisplayCadence.range(maximumFramesPerSecond: peak) == .default)
    }
    for peak in [24, 48, 60, 75, 80, 90, 120, 144, 165, 240, 360, 500] {
        let rates = DisplayCadence.range(maximumFramesPerSecond: peak)
        precondition(rates.maximum == Float(peak) && rates.preferred == Float(peak))
        precondition(rates.minimum == Float(min(peak, 80)))
    }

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
    precondition(path.matchesAnchor(interrupted))
    precondition(!path.matchesAnchor(interrupted.offsetBy(dx: 600, dy: 0)))
    precondition(!path.matchesAnchor(interrupted.offsetBy(dx: 0, dy: -100)))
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
        var simulatedVisibility = true
        override var isVisible: Bool { simulatedVisibility }
        weak var resizeLink: CADisplayLink?

        override func displayLink(target: Any, selector: Selector) -> CADisplayLink {
            let link = super.displayLink(target: target, selector: selector)
            resizeLink = link
            return link
        }
    }
    let panel = TestWindow(
        contentRect: list, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let field = SearchField(frame: NSRect(x: 44, y: 12, width: 472, height: 26))
    field.wantsLayer = true
    panel.contentView?.addSubview(field)
    let rates = DisplayCadence.range(maximumFramesPerSecond: panel.screen?.maximumFramesPerSecond ?? 0)
    LauncherMotion.reveal(field)
    let reveal = field.layer?.animation(forKey: LauncherMotion.revealKey)
    precondition((reveal != nil) == LauncherMotion.allowed && field.alphaValue == 1)
    if let reveal { precondition(reveal.preferredFrameRateRange == rates) }
    for style: CompletionMotion in [.answer, .expression, .suggestion] {
        field.showCompletion(style)
        let group = field.layer?.animation(forKey: SearchField.completionAnimationKey) as? CAAnimationGroup
        precondition((group != nil) == LauncherMotion.allowed)
        if let group {
            precondition(group.preferredFrameRateRange == rates)
            precondition(
                group.animations?.allSatisfy {
                    $0.duration == group.duration && $0.preferredFrameRateRange == rates
                } == true)
            let move = group.animations?.first as? CABasicAnimation
            precondition(move?.keyPath == "position.y" && move?.isAdditive == true)
            precondition((move?.fromValue as? NSNumber)?.doubleValue == style.rise)
            precondition(group.duration <= 0.15 && field.frame.minY == 12)
        }
        field.cancelCompletionMotion()
        precondition(field.layer?.animation(forKey: SearchField.completionAnimationKey) == nil)
    }

    // A display link retains its target until invalidated, even if an offscreen window stops ticking.
    weak var owner: PanelResize?
    autoreleasepool {
        let resize = PanelResize()
        owner = resize
        resize.update(panel, to: calculator, animated: true)
        if LauncherMotion.allowed && panel.screen?.frame.intersects(calculator) == true {
            guard let link = panel.resizeLink else { preconditionFailure() }
            precondition(link.preferredFrameRateRange == rates)
            link.preferredFrameRateRange = .default
            resize.update(panel, to: interrupted, animated: true)
            precondition(panel.resizeLink === link && link.preferredFrameRateRange == rates)
        } else {
            precondition(panel.resizeLink == nil && panel.frame == calculator)
        }
        panel.simulatedVisibility = false
        resize.update(panel, to: interrupted, animated: true)
        precondition(panel.frame == interrupted)
    }
    precondition(owner == nil)
    field.layer?.removeAnimation(forKey: LauncherMotion.revealKey)
    LauncherMotion.reveal(field)
    field.showCompletion(.answer)
    precondition(field.layer?.animation(forKey: LauncherMotion.revealKey) == nil)
    precondition(field.layer?.animation(forKey: SearchField.completionAnimationKey) == nil)
}
