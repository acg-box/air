import SwiftUI

/// Only the highlight moves. The buttons keep their SwiftUI layout and hit areas.
struct SettingsSelection: NSViewRepresentable {
    static let cornerRadius: CGFloat = 8

    struct Bounds: PreferenceKey {
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
            value = nextValue() ?? value
        }
    }

    final class Surface: NSView {
        override var isFlipped: Bool { true }
        let highlight = CALayer()
    }

    let row: CGRect

    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        view.wantsLayer = true
        view.highlight.cornerRadius = Self.cornerRadius
        view.highlight.cornerCurve = .continuous
        view.layer?.addSublayer(view.highlight)
        return view
    }

    func updateNSView(_ view: Surface, context: Context) {
        let highlight = view.highlight
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        highlight.backgroundColor =
            context.environment.settingsTheme.accent.opacity(0.18).resolve(in: context.environment).cgColor
        highlight.borderWidth = context.environment.colorSchemeContrast == .increased ? 1 : 0
        highlight.borderColor = Color.secondary.resolve(in: context.environment).cgColor
        if !LauncherMotion.allowed { highlight.removeAnimation(forKey: "position.y") }
        let previous = highlight.frame
        guard previous != row else { return }

        // Retarget an interrupted slide from the on-screen position.
        let start = (highlight.presentation() ?? highlight).position.y
        highlight.frame = row
        highlight.removeAnimation(forKey: "position.y")
        guard previous.size == row.size, start != row.midY, view.window?.isVisible == true,
            LauncherMotion.allowed
        else { return }
        let slide = CABasicAnimation(keyPath: "position.y")
        slide.fromValue = start
        slide.toValue = row.midY
        slide.duration = 0.155
        slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
        DisplayCadence.apply(slide, in: view.window)
        highlight.add(slide, forKey: "position.y")
    }
}
