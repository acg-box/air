import SwiftUI

/// Group by weight. Only window titles and supporting copy change size.
extension Font {
    static let settingsTitle = Font.title2.weight(.semibold)
    static let settingsSection = Font.body.weight(.semibold)
    static let settingsLabel = Font.body
    static let settingsNote = Font.callout
}

extension View {
    func settingsAction() -> some View {
        buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.regular)
            .font(.settingsLabel)
            .foregroundStyle(.primary)
    }
}

/// The same section layout serves preference rows, searchable lists and permission guidance.
struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.settingsTheme.group) private var group
    @State private var scrollerWidth: CGFloat = 0
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { viewport in
            let width = viewport.size.width
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(sections: content) { section in
                        if !section.content.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                if !section.header.isEmpty {
                                    section.header
                                        .font(.settingsSection)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(subviews: section.content) { row in
                                        if row.id != section.content.first?.id {
                                            Rectangle().fill(
                                                .primary.opacity(contrast == .increased ? 0.32 : 0.075)
                                            ).frame(height: 0.5)
                                        }
                                        row
                                            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                                            .padding(.vertical, 4)
                                    }
                                }
                                .font(.settingsLabel)
                                .padding(.vertical, 3)
                                .padding(.horizontal, 12)
                                .background(group, in: .rect(cornerRadius: 13))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 13)
                                        .strokeBorder(
                                            .primary.opacity(contrast == .increased ? 0.35 : 0.065),
                                            lineWidth: 0.75
                                        )
                                        .allowsHitTesting(false)
                                }
                                .padding(.horizontal, -12)
                                if !section.footer.isEmpty {
                                    section.footer
                                        .font(.settingsNote)
                                        .foregroundStyle(.primary.opacity(contrast == .increased ? 1 : 0.68))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                .padding(.leading, 28)
                .padding(.trailing, max(16, 28 - scrollerWidth))
                .padding(.top, 4)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .onGeometryChange(for: CGFloat.self) { content in
                    min(16, max(0, width - content.size.width))
                } action: {
                    scrollerWidth = $0
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .settingsAction()
            .toggleStyle(SettingsSwitchStyle())
        }
    }
}

struct PreferenceToggle: View {
    let title: String
    @Binding var isOn: Bool
    var symbol: String?
    var detail: String?

    init(_ title: String, isOn: Binding<Bool>, symbol: String? = nil, detail: String? = nil) {
        self.title = title
        _isOn = isOn
        self.symbol = symbol
        self.detail = detail
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                if let symbol {
                    SettingsIconLabel(title, symbol)
                } else {
                    Text(title).font(.settingsLabel)
                }
                if let detail {
                    Text(detail).font(.settingsNote).foregroundStyle(.secondary)
                        .padding(.leading, symbol == nil ? 0 : 26)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .controlSize(.mini)
    }
}

struct SettingsActionRow<Actions: View, Label: View>: View {
    @ViewBuilder var actions: Actions
    @ViewBuilder var label: Label

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) { label }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            actions
        }
        .accessibilityElement(children: .contain)
    }
}

struct SettingsIconLabel: View {
    @Environment(\.settingsTheme.glyph) private var glyph
    let title: String
    let symbol: String

    init(_ title: String, _ symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.settingsLabel).frame(width: 18)
                .foregroundStyle(glyph.opacity(0.86)).accessibilityHidden(true)
            Text(title).font(.settingsLabel).fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
        }
    }
}
