import SwiftUI

struct AppearanceSettings: View {
    @Bindable var preferences: Preferences
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Form {
            Section {
                Picker(tr("Mode"), selection: $preferences.appearance) {
                    Text(tr("System")).tag("system")
                    Text(tr("Light")).tag("light")
                    Text(tr("Dark")).tag("dark")
                }
                .pickerStyle(.segmented)
            }
            Section {
                LauncherPreview(glass: preferences.glass)
                    .listRowInsets(EdgeInsets())
                Picker(tr("Theme"), selection: $preferences.glass.theme) {
                    ForEach(LauncherTheme.allCases, id: \.self) { theme in
                        if let palette = theme.palette(dark: scheme == .dark) {
                            Label {
                                Text(theme.rawValue)
                            } icon: {
                                Image(nsImage: palette.swatch).renderingMode(.original)
                            }
                            .tag(theme)
                        } else {
                            Label(tr("Auto"), systemImage: "circle.lefthalf.filled").tag(theme)
                        }
                    }
                }
                .pickerStyle(.menu)
                Picker(tr("Liquid Glass"), selection: $preferences.glass.style) {
                    Text(tr("Regular")).tag(LauncherGlass.Style.regular)
                    Text(tr("Clear")).tag(LauncherGlass.Style.clear)
                }
                .pickerStyle(.segmented)
                .disabled(reduceTransparency)
                LabeledContent(tr("Window tint")) {
                    HStack(spacing: 12) {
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
                        .frame(maxWidth: 208)
                        Text(tintPercent).monospacedDigit()
                            .fixedSize()
                            .frame(minWidth: 44, alignment: .trailing)
                            .accessibilityHidden(true)
                    }
                }
                .disabled(reduceTransparency)
            } header: {
                HStack {
                    Text(tr("Launcher"))
                    Spacer()
                    Button(tr("Reset Glass")) { preferences.glass = LauncherGlass() }
                        .buttonStyle(.link)
                        .font(.callout)
                        .disabled(preferences.glass == LauncherGlass())
                }
            } footer: {
                if reduceTransparency {
                    Text(tr("Reduce transparency is on in System Settings → Accessibility → Display."))
                } else if preferences.glass.style == .clear {
                    Text(
                        tr(
                            "Clear shows more behind Air. Increase the tint or choose Regular over busy backgrounds."
                        )
                    )
                } else {
                    Text(
                        preferences.glass.theme == .auto
                            ? tr("Auto uses the Mac accent color and lets the glass reflect the background.")
                            : tr("Each theme has a light and a dark palette. App icons follow macOS.")
                    )
                }
            }
            let ids = [SystemAction.toggleTheme, .lightMode, .darkMode].map(\.rawValue)
            let system = preferences.actions.filter { ids.contains($0.id) }
            Section(tr("System shortcuts")) {
                ForEach(system) { action in
                    ShortcutRow(preferences: preferences, action: action)
                }
            }
            Section(tr("System keywords")) {
                ForEach(system) { action in
                    KeywordRow(preferences: preferences, action: action)
                }
            }
        }
    }

    private var tintPercent: String {
        (preferences.glass.tint / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }
}

extension LauncherPalette {
    fileprivate var swatch: NSImage {
        NSImage(size: NSSize(width: 26, height: 16), flipped: false) { rect in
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
            .frame(height: 40)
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
        .frame(maxWidth: .infinity, minHeight: 144)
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
                    .offset(x: -76, y: -48)
                Ellipse()
                    .fill(.black.opacity(0.22))
                    .rotationEffect(.degrees(-21))
                    .scaleEffect(x: 1.35, y: 1.12)
                    .offset(x: 100, y: 104)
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
        .frame(height: 27)
    }
}
