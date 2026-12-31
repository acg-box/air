import SwiftUI

/// Share the launcher's palette. The settings canvas stays opaque so text and
/// fields remain legible even when the launcher uses clear glass with no tint.
struct SettingsTheme: EnvironmentKey {
    let canvas: Color
    let text: Color
    let accent: Color
    let glyph: Color
    let group: Color

    static let defaultValue = SettingsTheme()

    private init() {
        canvas = Color(nsColor: .windowBackgroundColor)
        text = .primary
        accent = .accentColor
        glyph = .secondary
        group = .primary.opacity(0.04)
    }

    @MainActor
    init(_ theme: LauncherTheme, dark: Bool, increasedContrast: Bool) {
        let palette = increasedContrast ? nil : theme.palette(dark: dark)
        let ink = LauncherInk(theme: theme, dark: dark, contrast: increasedContrast)
        canvas = palette.map { Color(nsColor: $0.fill) } ?? Color(nsColor: .windowBackgroundColor)
        text = palette.map { Color(nsColor: $0.text) } ?? .primary
        accent = palette.map { Color(nsColor: $0.highlight) } ?? .accentColor
        glyph = increasedContrast ? .primary : Color(nsColor: ink.selectedIcon)
        group = dark ? text.opacity(0.055) : Color.white.opacity(palette == nil ? 0.85 : 0.46)
    }
}

extension EnvironmentValues {
    var settingsTheme: SettingsTheme {
        get { self[SettingsTheme.self] }
        set { self[SettingsTheme.self] = newValue }
    }
}

struct SettingsSurface: ViewModifier {
    let theme: LauncherTheme
    var drawsBackground = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let colors = SettingsTheme(theme, dark: scheme == .dark, increasedContrast: contrast == .increased)
        content
            .foregroundStyle(colors.text)
            .tint(colors.accent)
            .environment(\.settingsTheme, colors)
            .background {
                if drawsBackground {
                    colors.canvas
                        .overlay {
                            LinearGradient(
                                colors: [
                                    colors.accent.opacity(contrast == .increased ? 0 : 0.072), .clear, .clear,
                                ],
                                startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                        .ignoresSafeArea()
                }
            }
    }
}

/// The native mini switch loses its color when the window resigns key.
/// Tint the track underneath so the native thumb, drag and focus ring stay intact.
struct SettingsSwitchStyle: ToggleStyle {
    @Environment(\.settingsTheme.accent) private var accent
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(accent)
            .background(alignment: .trailing) {
                Capsule().fill(accent)
                    .frame(width: 35, height: 15)
                    .opacity(configuration.isOn ? (enabled ? 0.76 : 0.24) : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isOn)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}
