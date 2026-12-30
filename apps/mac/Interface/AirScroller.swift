import AppKit
import SwiftUI

/// Keep AppKit's full drag target and system visibility policy. Only the ink is narrower.
final class AirScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }

    static func install(on scroll: NSScrollView) {
        guard let original = scroll.verticalScroller, !(original is AirScroller) else { return }
        let replacement = AirScroller(frame: original.frame)
        replacement.controlSize = .small
        scroll.verticalScroller = replacement
        // A form can already be laid out before it enters the host.
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func drawKnob() {
        let knob = rect(for: .knob)
        guard !knob.isEmpty, isEnabled else { return }
        let scale = window?.backingScaleFactor ?? 1
        let x = ((bounds.midX - 2) * scale).rounded() / scale
        let slider = NSRect(x: x, y: knob.minY, width: 4, height: knob.height)
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        NSColor.labelColor.withAlphaComponent(contrast || isHighlighted ? 0.60 : 0.36).setFill()
        NSBezierPath(roundedRect: slider, xRadius: 2, yRadius: 2).fill()
    }
}

/// Settings forms and setup can replace their scroll view when the page changes.
final class AirFormHost<Content: View>: NSHostingView<Content> {
    override func layout() {
        super.layout()
        func apply(to view: NSView) {
            if let scroll = view as? NSScrollView {
                AirScroller.install(on: scroll)
                return
            }
            for child in view.subviews { apply(to: child) }
        }
        apply(to: self)
    }
}
