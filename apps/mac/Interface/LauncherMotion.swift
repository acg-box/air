import AppKit

@MainActor enum LauncherMotion {
    static let revealKey = "Air.reveal"

    static var allowed: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !NSWorkspace.shared.isVoiceOverEnabled
    }

    static func reveal(_ view: NSView) {
        guard view.window?.isVisible == true, !view.isHidden, allowed, let layer = view.layer,
            layer.animation(forKey: revealKey) == nil
        else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.62
        fade.toValue = 1
        fade.duration = 0.09
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        DisplayCadence.apply(fade, in: view.window)
        layer.add(fade, forKey: revealKey)
    }
}

enum CompletionMotion {
    case answer, expression, suggestion

    // A rounded result can expand into a fraction or a function. Give that
    // expression a shorter entrance than a number carried up from the row.
    var rise: CGFloat {
        switch self {
        case .answer: 16
        case .expression: 7
        case .suggestion: 4
        }
    }
}

extension SearchField {
    static let completionAnimationKey = "Air.completion"

    func cancelCompletionMotion() {
        layer?.removeAnimation(forKey: Self.completionAnimationKey)
    }

    func showCompletion(_ motion: CompletionMotion) {
        guard window?.isVisible == true, LauncherMotion.allowed, let layer,
            layer.animation(forKey: Self.completionAnimationKey) == nil
        else { return }
        // Animate the live field in the flipped canvas. Its text, selection
        // and hit area already reflect the edit, even before the first frame.
        let move = CABasicAnimation(keyPath: "position.y")
        move.isAdditive = true
        move.fromValue = motion.rise
        move.toValue = 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = motion == .answer ? 0.22 : 0.52
        fade.toValue = 1
        let group = CAAnimationGroup()
        group.duration = motion == .suggestion ? 0.09 : 0.125
        move.duration = group.duration
        fade.duration = group.duration
        group.animations = [move, fade]
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        DisplayCadence.apply(group, in: window)
        layer.add(group, forKey: Self.completionAnimationKey)
    }
}

// Lay out the new results once. Only the window edges follow the display
// clock, so an interrupted resize never queues a query or moves a row's hit area.
@MainActor final class PanelResize: NSObject {
    struct Path {
        let from: CGRect
        let to: CGRect

        var keepsRowsInPlace: Bool {
            matchesAnchor(from)
        }

        func matchesAnchor(_ rect: CGRect) -> Bool {
            rect.maxY == to.maxY && rect.minX == to.minX && rect.width == to.width
        }

        func frame(at progress: Double) -> CGRect {
            guard keepsRowsInPlace else { return to }
            guard progress > 0 else { return from }
            guard progress < 1 else { return to }
            let remaining = 1 - progress
            let t = 1 - remaining * remaining * remaining
            let height = from.height + ((to.height - from.height) * t).rounded()
            return CGRect(x: to.minX, y: to.maxY - height, width: to.width, height: height)
        }
    }

    private weak var window: NSWindow?
    private var path: Path?
    private var link: CADisplayLink?
    private var start: CFTimeInterval = 0
    private var duration: CFTimeInterval = 0

    func update(_ window: NSWindow, to target: CGRect, animated: Bool) {
        let current = window.frame
        let route = Path(from: current, to: target)
        guard current != target, animated, route.keepsRowsInPlace, window.isVisible, LauncherMotion.allowed,
            let screen = window.screen, screen.frame.intersects(target)
        else {
            stop()
            if current != target { window.setFrame(target, display: true) }
            return
        }
        if self.window !== window { stop() }
        if let link {
            DisplayCadence.apply(link, in: window)
            if path?.to == target { return }
        }
        self.window = window
        path = route
        start = CACurrentMediaTime()
        let delta = abs(current.height - target.height)
        duration = min(0.135, 0.08 + delta * 0.00025)
        if link == nil {
            let link = window.displayLink(target: self, selector: #selector(step))
            DisplayCadence.apply(link, in: window)
            self.link = link
            link.add(to: .main, forMode: .common)
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
        path = nil
        window = nil
    }

    @objc private func step(_ sender: CADisplayLink) {
        guard sender === link else { return }
        guard let window, window.isVisible, let path, path.matchesAnchor(window.frame) else {
            stop()
            return
        }
        DisplayCadence.apply(sender, in: window)
        let t = LauncherMotion.allowed ? (sender.targetTimestamp - start) / duration : 1
        let next = path.frame(at: t)
        if next == path.to { stop() }
        if next != window.frame {
            window.setFrame(next, display: false)
            window.invalidateShadow()
        }
    }
}
