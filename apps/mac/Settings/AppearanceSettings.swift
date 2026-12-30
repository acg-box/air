import SwiftUI

struct AppearanceSettings: View {
    @Bindable var preferences: Preferences
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        SettingsPage {
            Section {
                HStack {
                    Text(tr("Mode")).accessibilityHidden(true)
                    Spacer()
                    Picker(tr("Mode"), selection: $preferences.appearance) {
                        Text(tr("System")).tag("system")
                        Text(tr("Light")).tag("light")
                        Text(tr("Dark")).tag("dark")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 212)
                }
            }
            Section {
                LauncherPreview(glass: preferences.glass)
                ThemePicker(selection: $preferences.glass.theme)
                HStack {
                    Text(tr("Liquid Glass")).accessibilityHidden(true)
                    Spacer()
                    Picker(tr("Liquid Glass"), selection: $preferences.glass.style) {
                        Text(tr("Regular")).tag(LauncherGlass.Style.regular)
                        Text(tr("Clear")).tag(LauncherGlass.Style.clear)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 212)
                }
                .disabled(reduceTransparency)
                HStack {
                    Text(tr("Window tint")).accessibilityHidden(true)
                    Spacer()
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { preferences.glass.tint },
                                set: { preferences.glass.tint = $0.rounded() }
                            ), in: 0...100
                        ) {
                            Text(tr("Window tint"))
                        }
                        .labelsHidden()
                        .accessibilityValue(tintPercent)
                        Text(tintPercent).font(.callout).monospacedDigit()
                            .frame(width: 42, alignment: .trailing)
                            .accessibilityHidden(true)
                    }
                    .frame(width: 212)
                }
                .disabled(reduceTransparency)
            } header: {
                HStack {
                    Text(tr("Launcher"))
                    Spacer()
                    Button(tr("Reset Glass")) { preferences.glass = LauncherGlass() }
                        .settingsAction()
                        .padding(.trailing, 8)
                        .disabled(preferences.glass == LauncherGlass())
                }
            } footer: {
                Text(glassHelp)
            }
            CommandSection(preferences: preferences, ids: ["toggleTheme", "lightMode", "darkMode"])
        }
    }

    private var tintPercent: String {
        (preferences.glass.tint / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    private var glassHelp: String {
        if reduceTransparency {
            tr("Reduce transparency is on in System Settings → Accessibility → Display.")
        } else if preferences.glass.style == .clear {
            tr("Clear shows more behind Air. Increase the tint or choose Regular over busy backgrounds.")
        } else if preferences.glass.theme == .auto {
            tr("Auto uses the Mac accent color and lets the glass reflect the background.")
        } else {
            tr("Each theme has a light and a dark palette. App icons follow macOS.")
        }
    }
}

private struct ThemePicker: View {
    @Binding var selection: LauncherTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(tr("Theme")).accessibilityHidden(true)
                Spacer()
                Picker(tr("Theme"), selection: $selection) {
                    ForEach(LauncherTheme.allCases, id: \.self) { theme in
                        Label {
                            Text(name(theme))
                        } icon: {
                            swatch(theme)
                        }
                        .tag(theme)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            HStack(spacing: 0) {
                ForEach(LauncherTheme.allCases, id: \.self) { theme in
                    let selected = selection == theme
                    Button {
                        selection = theme
                    } label: {
                        swatch(theme)
                            .frame(width: 24, height: 16)
                            .padding(3)
                            .overlay {
                                if selected {
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(
                                            contrast == .increased ? Color.primary : .accentColor,
                                            lineWidth: 2)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(name(theme))
                    .accessibilityLabel(name(theme))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private func name(_ theme: LauncherTheme) -> String {
        theme == .auto ? tr("Auto") : theme.rawValue
    }

    private func swatch(_ theme: LauncherTheme) -> Image {
        if let palette = theme.palette(dark: scheme == .dark) {
            return Image(nsImage: palette.swatch).renderingMode(.original)
        }
        return Image(systemName: "circle.lefthalf.filled")
    }
}

extension LauncherPalette {
    fileprivate var swatch: NSImage {
        NSImage(size: NSSize(width: 24, height: 16), flipped: false) { rect in
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            self.fill.setFill()
            shape.fill()
            NSColor(white: 0.5, alpha: 0.3).setStroke()
            shape.stroke()
            self.highlight.setFill()
            NSBezierPath(roundedRect: NSRect(x: 4, y: 9, width: 10, height: 2), xRadius: 1, yRadius: 1).fill()
            self.text.setFill()
            NSBezierPath(roundedRect: NSRect(x: 4, y: 5, width: 16, height: 2), xRadius: 1, yRadius: 1).fill()
            return true
        }
    }
}

private struct LauncherPreview: View {
    let glass: LauncherGlass
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        let ink = LauncherInk(theme: glass.theme, dark: scheme == .dark, contrast: contrast == .increased)
        let tint = glass.background(dark: scheme == .dark, reduceTransparency: reduceTransparency)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .fontWeight(.medium).foregroundStyle(Color(nsColor: ink.selectedIcon))
                    .frame(width: 18)
                Text(tr("Search"))
                Spacer()
                Image(systemName: "gearshape").font(.callout).foregroundStyle(Color(nsColor: ink.idleIcon))
                    .frame(width: 18)
            }
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 13)
            .frame(height: 36)
            VStack(spacing: 1) {
                row(tr("Clipboard History"), icon: "clipboard", key: "⌘1", tint: ink.selectedIcon)
                    .background(Color(nsColor: ink.selection), in: .rect(cornerRadius: 7))
                row(tr("Audio Input"), icon: "mic", key: "⌘2", tint: ink.idleIcon)
            }
            .padding([.horizontal, .bottom], 5)
        }
        .foregroundStyle(Color(nsColor: ink.primary))
        .frame(maxWidth: 330)
        .background(Color(nsColor: tint), in: shape)
        .glassEffect(glass.style == .clear ? .clear : .regular, in: shape)
        .clipShape(shape)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity)
        .frame(height: 114)
        .background {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.26, green: 0.43, blue: 0.49), Color(red: 0.70, green: 0.79, blue: 0.80),
                    ],
                    startPoint: .bottomLeading, endPoint: .topTrailing)
                Ellipse()
                    .fill(.white.opacity(0.26))
                    .rotationEffect(.degrees(-21))
                    .scaleEffect(x: 1.25, y: 0.69)
                    .offset(x: -76, y: -38)
                Ellipse()
                    .fill(.black.opacity(0.22))
                    .rotationEffect(.degrees(-21))
                    .scaleEffect(x: 1.35, y: 1.12)
                    .offset(x: 100, y: 82)
            }
            .clipped()
        }
        .clipShape(.rect(cornerRadius: 9))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func row(_ title: String, icon: String, key: String, tint: NSColor) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 18).foregroundStyle(Color(nsColor: tint))
            Text(title)
            Spacer()
            Text(key).font(.caption).foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .frame(height: 25)
    }
}
