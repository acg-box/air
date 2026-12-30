import AppKit

@MainActor enum DisplayCadence {
    static func range(maximumFramesPerSecond maximum: Int) -> CAFrameRateRange {
        guard maximum > 0 else { return .default }
        let peak = Float(maximum)
        // Match Native Shell during interactive motion. The system chooses the actual cadence.
        return CAFrameRateRange(minimum: min(80, peak), maximum: peak, preferred: peak)
    }

    static func range(for window: NSWindow?) -> CAFrameRateRange {
        range(maximumFramesPerSecond: window?.screen?.maximumFramesPerSecond ?? 0)
    }

    static func apply(_ animation: CAAnimation, in window: NSWindow?) {
        let rates = range(for: window)
        func configure(_ animation: CAAnimation) {
            animation.preferredFrameRateRange = rates
            if let children = (animation as? CAAnimationGroup)?.animations {
                for child in children { configure(child) }
            }
        }
        configure(animation)
    }

    static func apply(_ link: CADisplayLink, in window: NSWindow) {
        // A window display link follows a new screen, but keeps its previous rate request.
        let rates = range(for: window)
        if link.preferredFrameRateRange != rates { link.preferredFrameRateRange = rates }
    }
}
