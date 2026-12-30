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
    @State private var scrollerWidth: CGFloat = 0
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { viewport in
            let width = viewport.size.width
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(sections: content) { section in
                        if !section.content.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                if !section.header.isEmpty {
                                    section.header
                                        .font(.settingsSection)
                                        .foregroundStyle(.primary)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(subviews: section.content) { row in
                                        if row.id != section.content.first?.id {
                                            Divider().opacity(contrast == .increased ? 1 : 0.30)
                                        }
                                        row
                                            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                                            .padding(.vertical, 4)
                                    }
                                }
                                .font(.settingsLabel)
                                if !section.footer.isEmpty {
                                    section.footer
                                        .font(.settingsNote)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                .padding(.leading, 22)
                .padding(.trailing, 22 - scrollerWidth)
                .padding(.top, 4)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .onGeometryChange(for: CGFloat.self) { content in
                    min(16, max(0, width - content.size.width))
                } action: {
                    scrollerWidth = $0
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .settingsAction()
            .toggleStyle(.switch)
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
        .toggleStyle(.switch)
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
    let title: String
    let symbol: String

    init(_ title: String, _ symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.settingsLabel).frame(width: 18)
                .foregroundStyle(.primary.opacity(0.72)).accessibilityHidden(true)
            Text(title).font(.settingsLabel).fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
        }
    }
}
