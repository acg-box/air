import SwiftUI

struct PositionSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            HStack(spacing: 6) {
                choice(.center, tr("Center"))
                choice(.upper, tr("Upper Center"))
                choice(.custom, tr("Custom"))
            }
            if preferences.position.mode == .custom {
                HStack(spacing: 20) {
                    PositionPreview(position: $preferences.position)
                    Grid(horizontalSpacing: 10, verticalSpacing: 12) {
                        axis(tr("From left"), value: $preferences.position.horizontal)
                        axis(tr("From top"), value: $preferences.position.vertical)
                    }
                    .font(.callout)
                }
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
                        .padding(.trailing, 8)
                        .layoutPriority(1)
                }
            }
        }
    }

    private func choice(_ mode: LauncherPosition.Mode, _ title: String) -> some View {
        let chosen = preferences.position.mode == mode
        let x = mode == .custom ? preferences.position.horizontal : 50
        let y = mode == .custom ? preferences.position.vertical : mode == .upper ? 25 : 50
        let color = chosen ? Color.accentColor : Color.secondary
        return Button {
            preferences.position.mode = mode
        } label: {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(color.opacity(0.65))
                    .frame(width: 26, height: 18)
                    .overlay(alignment: .topLeading) {
                        if mode == .custom && !chosen {
                            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                                .font(.system(size: 10)).frame(width: 26, height: 18)
                                .foregroundStyle(color)
                        } else {
                            RoundedRectangle(cornerRadius: 1.5).fill(color)
                                .frame(width: 12, height: 6)
                                .offset(x: 2 + x * 0.10, y: 2 + y * 0.08)
                        }
                    }
                    .accessibilityHidden(true)
                Text(title).font(.callout.weight(chosen ? .medium : .regular))
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(chosen ? Color.accentColor.opacity(0.11) : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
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

private struct PositionPreview: View {
    @Binding var position: LauncherPosition
    @State private var grab: CGSize?

    private let display = CGSize(width: 132, height: 80)
    private let launcher = CGSize(width: 46, height: 25)

    var body: some View {
        let travel = CGSize(width: display.width - launcher.width, height: display.height - launcher.height)
        let frame = CGRect(
            x: travel.width * position.horizontal / 100, y: travel.height * position.vertical / 100,
            width: launcher.width, height: launcher.height)
        RoundedRectangle(cornerRadius: 5)
            .fill(Color.accentColor)
            .overlay(alignment: .topLeading) {
                Image(systemName: "magnifyingglass").font(.system(size: 7, weight: .semibold))
                    .foregroundStyle(.white).padding(4)
            }
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .frame(width: display.width, height: display.height)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let start = drag.startLocation
                        if grab == nil {
                            grab =
                                frame.contains(start)
                                ? CGSize(width: start.x - frame.midX, height: start.y - frame.midY) : .zero
                        }
                        let x = drag.location.x - (grab?.width ?? 0) - frame.width / 2
                        let y = drag.location.y - (grab?.height ?? 0) - frame.height / 2
                        var updated = position
                        updated.horizontal = min(100, max(0, (x * 100 / travel.width).rounded()))
                        updated.vertical = min(100, max(0, (y * 100 / travel.height).rounded()))
                        if updated != position { position = updated }
                    }
                    .onEnded { _ in grab = nil }
            )
            .padding(4)
            .background(.primary.opacity(0.06), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.15)) }
            .accessibilityHidden(true)
    }
}
