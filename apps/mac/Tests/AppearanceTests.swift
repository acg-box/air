import AppKit

@MainActor func testAppearance() {
    let defaults = MemoryDefaults()
    defaults.set("unknown", forKey: "glass.style")
    defaults.set("unknown", forKey: "glass.theme")
    defaults.set(101, forKey: "glass.tint")
    var glass = LauncherGlass(defaults: defaults)
    precondition(glass == LauncherGlass())
    glass.style = .clear
    precondition(glass.theme == .auto && glass.tint == 35)
    precondition(LauncherTheme.tokyoNight.palette(dark: true)?.background == 0x1A1B26)
    precondition(LauncherTheme.tokyoNight.palette(dark: false)?.background == 0xE1E2E7)
    for theme in LauncherTheme.allCases {
        glass.theme = theme
        for tint in [0.0, 67.0, 100.0] {
            let previous = LauncherGlass(defaults: defaults)
            glass.tint = tint
            glass.save(to: defaults, replacing: previous)
            precondition(LauncherGlass(defaults: defaults) == glass)
            for dark in [false, true] {
                let colors = LauncherInk(theme: theme, dark: dark, contrast: false)
                precondition(colors.palette != nil && colors.idleIcon != colors.selectedIcon)
                let contrast = LauncherInk(theme: theme, dark: dark, contrast: true)
                precondition(contrast.palette == nil && contrast.idleIcon == .labelColor)
                let color = glass.background(dark: dark, reduceTransparency: false)
                precondition(abs(color.alphaComponent - tint / 100) < 0.0001)
                let opaque = glass.background(dark: dark, reduceTransparency: true)
                if let palette = theme.palette(dark: dark) {
                    precondition(opaque == palette.fill)
                    precondition(palette != theme.palette(dark: !dark))
                } else {
                    precondition(theme == .auto)
                }
                precondition(opaque.alphaComponent == 1)
            }
        }
    }
    LauncherGlass().save(to: defaults, replacing: glass)
    precondition(LauncherGlass(defaults: defaults) == LauncherGlass())

    let resources = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Resources")
    let mark = NSImage(contentsOf: resources.appending(path: "AirMenuTemplate.svg"))
    precondition(mark?.isValid == true && mark?.size == NSSize(width: 36, height: 36))
}
