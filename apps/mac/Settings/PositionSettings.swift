import SwiftUI

struct PositionSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            HStack(spacing: 10) {
                PositionChoice(mode: .center, title: tr("Center"), position: $preferences.position)
                PositionChoice(mode: .upper, title: tr("Upper Center"), position: $preferences.position)
                PositionChoice(mode: .custom, title: tr("Custom"), position: $preferences.position)
            }
            if preferences.position.mode == .custom {
                Grid(horizontalSpacing: 10, verticalSpacing: 8) {
                    axis(tr("From left"), value: $preferences.position.horizontal)
                    axis(tr("From top"), value: $preferences.position.vertical)
                }
                .controlSize(.small)
            }
        } header: {
            Text(tr("Launcher position"))
        } footer: {
            if preferences.position.mode == .custom {
                HStack {
                    Text(tr("Drag the preview. All displays share this position."))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(tr("Reset Position")) { preferences.position = LauncherPosition() }
                        .settingsAction()
                        .layoutPriority(1)
                }
            }
        }
    }

    private func axis(_ name: String, value: Binding<Double>) -> some View {
        let percent = (value.wrappedValue / 100).formatted(
            .percent.precision(.fractionLength(0)).locale(AirL10n.locale))
        return GridRow {
            Text(name).gridCellAnchor(.leading).accessibilityHidden(true)
            Slider(
                value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.rounded() }),
                in: 0...100
            ) { Text(name) }
            .labelsHidden()
            .accessibilityValue(percent)
            Text(percent).monospacedDigit().frame(width: 44, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}

private struct PositionChoice: View {
    @Environment(\.settingsTheme.accent) private var accent
    let mode: LauncherPosition.Mode
    let title: String
    @Binding var position: LauncherPosition
    @State private var grab: CGSize?

    private var selected: Bool { mode == position.mode }

    var body: some View {
        Button {
            position.mode = mode
        } label: {
            VStack(spacing: 4) {
                GeometryReader { proxy in
                    let display = CGRect(origin: .zero, size: proxy.size).insetBy(dx: 4, dy: 4)
                    let frame = panel(in: display)
                    PreviewWallpaper()
                        .overlay(alignment: .topLeading) {
                            searchBar
                                .frame(width: frame.width, height: frame.height)
                                .position(x: frame.midX, y: frame.midY)
                        }
                        .contentShape(.rect)
                        .simultaneousGesture(drag(in: display, panel: frame), isEnabled: mode == .custom)
                }
                .frame(height: 68)
                .clipShape(.rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.09)) }
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 11)
                        .strokeBorder(accent, lineWidth: 2)
                        .opacity(selected ? 1 : 0)
                }
                .accessibilityHidden(true)
                Text(title)
                    .font(.settingsLabel.weight(selected ? .medium : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
            }
            .contentShape(.rect)
            .animation(LauncherMotion.allowed ? .easeOut(duration: 0.12) : nil, value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var searchBar: some View {
        HStack(spacing: 3) {
            Image(systemName: "magnifyingglass")
            Capsule().fill(accent).frame(width: 1, height: 8)
            Spacer(minLength: 0)
            if mode == .custom { Image(systemName: "arrow.up.and.down.and.arrow.left.and.right") }
        }
        .font(.system(size: 7, weight: .semibold))
        .foregroundStyle(.primary.opacity(0.75))
        .padding(.horizontal, 5)
        .frame(maxHeight: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: 5))
        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
    }

    private func panel(in display: CGRect) -> CGRect {
        var preview = position
        preview.mode = mode
        let size = CGSize(width: (display.width * 0.49).rounded(), height: 16)
        var frame = preview.frame(in: display, size: size, openingHeight: size.height)
        // Convert the launcher's AppKit screen coordinates to the top-down SwiftUI preview.
        frame.origin.y = display.minY + display.maxY - frame.maxY
        return frame
    }

    private func drag(in display: CGRect, panel: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { drag in
                let start = drag.startLocation
                if grab == nil {
                    grab =
                        panel.contains(start)
                        ? CGSize(width: start.x - panel.midX, height: start.y - panel.midY) : .zero
                }
                let x = drag.location.x - (grab?.width ?? 0) - panel.width / 2 - display.minX
                let y = drag.location.y - (grab?.height ?? 0) - panel.height / 2 - display.minY
                var updated = position
                updated.mode = .custom
                updated.horizontal = min(100, max(0, (x * 100 / (display.width - panel.width)).rounded()))
                updated.vertical = min(100, max(0, (y * 100 / (display.height - panel.height)).rounded()))
                if updated != position { position = updated }
            }
            .onEnded { _ in grab = nil }
    }
}

/// A shared backdrop for the position thumbnails and the full Liquid Glass preview.
struct PreviewWallpaper: View {
    @Environment(\.settingsTheme.accent) private var accent
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let sky = accent.mix(with: .white, by: 0.81)
        let blue = accent.mix(with: .white, by: 0.28)
        let slate = accent.mix(with: .black, by: 0.35)
        let ink = accent.mix(with: .black, by: 0.76)
        Canvas { context, size in
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: size.width * x, y: size.height * y)
            }
            func fold(
                from start: CGFloat, to end: CGFloat, via first: CGPoint, _ second: CGPoint,
                colors: [Color]
            ) {
                var path = Path()
                path.move(to: point(0, start))
                path.addCurve(to: point(1, end), control1: first, control2: second)
                path.addLine(to: point(1, 1))
                path.addLine(to: point(0, 1))
                path.closeSubpath()
                context.fill(
                    path,
                    with: .linearGradient(
                        Gradient(colors: colors), startPoint: point(0.3, 0), endPoint: point(0.68, 1)))
            }
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    Gradient(colors: dark ? [slate, ink] : [sky, blue]), startPoint: .zero,
                    endPoint: point(0.88, 0.7)))
            fold(
                from: 0.18, to: 0.25, via: point(0.43, 0.93), point(0.69, -0.25),
                colors: dark ? [ink, blue, slate] : [blue, .white, sky])
            fold(
                from: 0.78, to: -0.12, via: point(0.44, 0.32), point(0.52, 0.92),
                colors: dark ? [blue, slate, ink] : [.white, sky, slate])
            fold(
                from: 1.04, to: 0.38, via: point(0.24, 0.35), point(0.67, 1.17),
                colors: dark ? [ink, blue, ink] : [slate, blue, sky])
        }
    }
}
