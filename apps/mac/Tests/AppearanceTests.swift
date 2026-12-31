import AppKit
import SwiftUI

@MainActor func testAppearance() {
    precondition(SettingsGroup.allCases.flatMap(\.tabs) == SettingsTab.allCases)
    precondition(SettingsSelection.cornerRadius < 13)
    let auto = LauncherInk(theme: .auto, dark: false, contrast: false)
    for dark in [false, true] {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        appearance.performAsCurrentDrawingAppearance {
            for icon in [auto.idleIcon, auto.selectedIcon] {
                let shade = icon.usingColorSpace(.sRGB)!
                precondition((shade.redComponent > 0.5) == dark)
                precondition(abs(shade.redComponent - shade.blueComponent) < 0.01)
            }
        }
    }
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
                let surface = SettingsTheme(theme, dark: dark, increasedContrast: false)
                let accessible = SettingsTheme(theme, dark: dark, increasedContrast: true)
                precondition(accessible.accent == .accentColor && accessible.text == .primary)
                if let palette = theme.palette(dark: dark) {
                    precondition(surface.canvas == Color(nsColor: palette.fill))
                    precondition(surface.accent == Color(nsColor: palette.highlight))
                    precondition(surface.text == Color(nsColor: palette.text))
                    precondition(colors.selectedIcon == colors.accent)
                    precondition(opaque == palette.fill)
                    precondition(palette != theme.palette(dark: !dark))
                } else {
                    precondition(theme == .auto && surface.accent == .accentColor)
                    precondition(colors.idleIcon == .secondaryLabelColor)
                    precondition(colors.selectedIcon == .labelColor)
                    precondition(colors.selection == colors.accent.withAlphaComponent(0.20))
                }
                precondition(opaque.alphaComponent == 1)
            }
        }
    }
    LauncherGlass().save(to: defaults, replacing: glass)
    precondition(LauncherGlass(defaults: defaults) == LauncherGlass())
}
