import Foundation

struct LauncherPosition: Equatable {
    enum Mode: String { case center, upper, custom }

    var mode = Mode.center
    var horizontal = 50.0
    var vertical = 50.0

    init() {}

    init(defaults: UserDefaults) {
        guard let saved = defaults.object(forKey: "launcher.position") as? [String: Any],
            let name = saved["mode"] as? String, let mode = Mode(rawValue: name),
            let x = saved["horizontal"] as? Double, (0...100).contains(x),
            let y = saved["vertical"] as? Double, (0...100).contains(y)
        else { return }
        self.mode = mode
        horizontal = x
        vertical = y
    }

    func save(to defaults: UserDefaults) {
        defaults.set(
            ["mode": mode.rawValue, "horizontal": horizontal, "vertical": vertical],
            forKey: "launcher.position")
    }

    // Percentages describe travel from the top left, so the same choice fits each display.
    func frame(in area: CGRect, size: CGSize, openingHeight: CGFloat) -> CGRect {
        let x = mode == .custom ? horizontal / 100 : 0.5
        let y = mode == .custom ? vertical / 100 : mode == .upper ? 0.25 : 0.5
        let width = min(area.width, size.width)
        let height = min(area.height, size.height)
        let left = area.minX + ((area.width - width) * x).rounded()
        let top = area.maxY - (max(0, area.height - openingHeight) * y).rounded()
        return CGRect(x: left, y: max(area.minY, top - height), width: width, height: height)
    }
}
