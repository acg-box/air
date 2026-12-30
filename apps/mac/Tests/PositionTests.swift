import Foundation

extension NativeTests {
    static func testPosition() {
        let defaults = MemoryDefaults()
        var position = LauncherPosition(defaults: defaults)
        precondition(position.mode == .center)
        let area = CGRect(x: -1_715, y: -35, width: 1_440, height: 882)
        for size in [CGSize(width: 560, height: 305), CGSize(width: 760, height: 336)] {
            let initial = position.frame(in: area, size: size, openingHeight: size.height)
            precondition(initial.midX == area.midX && abs(initial.midY - area.midY) <= 0.5)
            let compact = position.frame(
                in: area, size: CGSize(width: size.width, height: 89), openingHeight: size.height)
            precondition(compact.maxY == initial.maxY && compact.midX == initial.midX)
        }
        let panel = CGSize(width: 560, height: 305)
        position.mode = .upper
        let upper = position.frame(in: area, size: panel, openingHeight: panel.height)
        precondition(upper.midY > area.midY && upper.midX == area.midX && area.contains(upper))

        position.mode = .custom
        for x in [0.0, 37.0, 100.0] {
            for y in [0.0, 83.0, 100.0] {
                position.horizontal = x
                position.vertical = y
                position.save(to: defaults)
                precondition(LauncherPosition(defaults: defaults) == position)
                let frame = position.frame(in: area, size: panel, openingHeight: panel.height)
                precondition(abs(frame.minX - area.minX - (area.width - panel.width) * x / 100) <= 0.5)
                precondition(abs(area.maxY - frame.maxY - (area.height - panel.height) * y / 100) <= 0.5)
                let expanded = position.frame(in: area, size: panel, openingHeight: 89)
                precondition(area.contains(expanded))
                let small = CGRect(x: -420, y: 150, width: 400, height: 182)
                precondition(position.frame(in: small, size: panel, openingHeight: panel.height) == small)
            }
        }
        defaults.set(
            ["mode": "custom", "horizontal": 101.0, "vertical": 50.0], forKey: "launcher.position")
        precondition(LauncherPosition(defaults: defaults) == LauncherPosition())
    }
}
