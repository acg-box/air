import AppKit

struct LauncherPalette: Encodable, Equatable {
    let background: UInt32
    let foreground: UInt32
    let accent: UInt32

    init(_ background: UInt32, _ foreground: UInt32, _ accent: UInt32) {
        self.background = background
        self.foreground = foreground
        self.accent = accent
    }

    var fill: NSColor { color(background) }
    var text: NSColor { color(foreground) }
    var highlight: NSColor { color(accent) }

    private func color(_ value: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

enum LauncherTheme: String, CaseIterable {
    case auto = "Auto"
    case tokyoNight = "Tokyo Night"
    case catppuccin = "Catppuccin"
    case dracula = "Dracula"
    case everforest = "Everforest"
    case github = "GitHub"
    case gruvbox = "Gruvbox"
    case kanagawa = "Kanagawa"
    case nightfox = "Nightfox"
    case nord = "Nord"
    case one = "One"
    case rosePine = "Rosé Pine"
    case solarized = "Solarized"

    // Each pair follows the appearance of Air. Use stronger ink on the
    // translucent surface than a code editor uses on a solid background.
    func palette(dark: Bool) -> LauncherPalette? {
        switch self {
        case .auto: nil
        case .tokyoNight: dark ? .init(0x1A1B26, 0xD5DCFF, 0x7AA2F7) : .init(0xE1E2E7, 0x253665, 0x2E7DE9)
        case .catppuccin: dark ? .init(0x1E1E2E, 0xE1E6FB, 0xCBA6F7) : .init(0xEFF1F5, 0x35364D, 0x8839EF)
        case .dracula: dark ? .init(0x282A36, 0xF8F8F2, 0xBD93F9) : .init(0xFFFBEB, 0x1F1F1F, 0x644AC9)
        case .everforest: dark ? .init(0x2D353B, 0xF3E9D1, 0xA7C080) : .init(0xFDF6E3, 0x34403F, 0x8DA101)
        case .github: dark ? .init(0x0D1117, 0xF0F6FC, 0x4493F8) : .init(0xFFFFFF, 0x1F2328, 0x0969DA)
        case .gruvbox: dark ? .init(0x282828, 0xFBF1C7, 0xFE8019) : .init(0xFBF1C7, 0x282828, 0xAF3A03)
        case .kanagawa: dark ? .init(0x1F1F28, 0xE8E3CB, 0x7E9CD8) : .init(0xF2ECBC, 0x32324C, 0x4D699B)
        case .nightfox: dark ? .init(0x192330, 0xE1E3E4, 0x719CD6) : .init(0xF6F2EE, 0x3D2B5A, 0x2848A9)
        case .nord: dark ? .init(0x2E3440, 0xECEFF4, 0x88C0D0) : .init(0xECEFF4, 0x2E3440, 0x5E81AC)
        case .one: dark ? .init(0x282C34, 0xE3E7EF, 0x61AFEF) : .init(0xFAFAFA, 0x30333B, 0x4078F2)
        case .rosePine: dark ? .init(0x191724, 0xE0DEF4, 0xEBBCBA) : .init(0xFAF4ED, 0x393650, 0xD7827E)
        case .solarized: dark ? .init(0x002B36, 0xE3EDEB, 0x2AA198) : .init(0xFDF6E3, 0x073642, 0x2AA198)
        }
    }
}

@MainActor struct LauncherInk {
    let palette: LauncherPalette?
    let primary: NSColor
    let accent: NSColor
    let selectedIcon: NSColor
    let idleIcon: NSColor
    let selection: NSColor

    init(theme: LauncherTheme, dark: Bool, contrast: Bool) {
        if contrast {
            palette = nil
            primary = .labelColor
            accent = .labelColor
            selectedIcon = .labelColor
            idleIcon = .labelColor
            selection = NSColor.labelColor.withAlphaComponent(0.24)
            return
        }
        let preset = theme.palette(dark: dark)
        let colors =
            preset
            ?? LauncherPalette(
                dark ? 0x1B1B1B : 0xFBFBFB, dark ? 0xFAFAFA : 0x141414, Self.systemAccent(dark: dark))
        primary = colors.text
        let highlight = colors.highlight
        accent = highlight.blended(withFraction: dark ? 0.14 : 0.36, of: colors.text) ?? highlight
        // Auto reserves the system accent for focus and selection. Template symbols
        // resolve their own semantic colors against the current AppKit appearance.
        selectedIcon = preset == nil ? .labelColor : accent
        idleIcon = preset == nil ? .secondaryLabelColor : accent.withAlphaComponent(0.84)
        selection = accent.withAlphaComponent(0.20)
        palette = LauncherPalette(colors.background, colors.foreground, Self.rgb(accent))
    }

    private static func systemAccent(dark: Bool) -> UInt32 {
        var color = NSColor.controlAccentColor
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            color = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? color
        }
        return rgb(color)
    }

    private static func rgb(_ value: NSColor) -> UInt32 {
        guard let color = value.usingColorSpace(.sRGB) else { return 0x007AFF }
        func byte(_ component: CGFloat) -> UInt32 { UInt32((min(1, max(0, component)) * 255).rounded()) }
        return byte(color.redComponent) << 16 | byte(color.greenComponent) << 8 | byte(color.blueComponent)
    }
}

struct LauncherGlass: Equatable {
    enum Style: String { case regular, clear }

    var style = Style.regular
    var tint = 35.0
    var theme = LauncherTheme.auto

    init() {}

    init(defaults: UserDefaults) {
        style = Style(rawValue: defaults.string(forKey: "glass.style") ?? "") ?? .regular
        theme = LauncherTheme(rawValue: defaults.string(forKey: "glass.theme") ?? "") ?? .auto
        if let value = defaults.object(forKey: "glass.tint") as? Int, (0...100).contains(value) {
            tint = Double(value)
        }
    }

    func save(to defaults: UserDefaults, replacing old: Self) {
        if style != old.style { defaults.set(style.rawValue, forKey: "glass.style") }
        if theme != old.theme { defaults.set(theme.rawValue, forKey: "glass.theme") }
        if tint != old.tint { defaults.set(Int(tint.rounded()), forKey: "glass.tint") }
    }

    // Only tint the material. Leave label and icon opacity unchanged.
    func background(dark: Bool, reduceTransparency: Bool) -> NSColor {
        let base = theme.palette(dark: dark)?.fill ?? NSColor(white: dark ? 0.105 : 0.985, alpha: 1)
        return reduceTransparency ? base : base.withAlphaComponent(tint / 100)
    }
}
