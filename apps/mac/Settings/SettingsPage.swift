import SwiftUI

extension View {
    func settingsAction() -> some View {
        buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle(radius: 6))
            .controlSize(.small)
            .font(.system(size: 12))
            .foregroundStyle(.primary)
    }
}

/// The same section layout serves preference rows, searchable lists and permission guidance.
struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(sections: content) { section in
                    if !section.content.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            if !section.header.isEmpty {
                                section.header
                                    .font(.callout.weight(.semibold))
                                    .accessibilityAddTraits(.isHeader)
                                    .padding(.horizontal, 3)
                            }
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(subviews: section.content) { row in
                                    if row.id != section.content.first?.id {
                                        Divider().opacity(contrast == .increased ? 1 : 0.65)
                                    }
                                    row
                                        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                                        .padding(.vertical, 4)
                                }
                            }
                            .font(.system(size: 12.5))
                            .padding(.horizontal, 11)
                            .background(
                                .primary.opacity(scheme == .dark ? 0.06 : 0.034),
                                in: .rect(cornerRadius: 10)
                            )
                            .overlay {
                                if contrast == .increased {
                                    RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary)
                                }
                            }
                            if !section.footer.isEmpty {
                                section.footer
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 3)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .settingsAction()
        .toggleStyle(.switch)
    }
}

struct PreferenceToggle: View {
    let title: String
    @Binding var isOn: Bool
    var detail: String?

    init(_ title: String, isOn: Binding<Bool>, detail: String? = nil) {
        self.title = title
        _isOn = isOn
        self.detail = detail
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5))
                if let detail {
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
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
            Image(systemName: symbol).font(.system(size: 12.5)).frame(width: 18)
                .foregroundStyle(.primary.opacity(0.72)).accessibilityHidden(true)
            Text(title).font(.system(size: 12.5)).lineLimit(2).multilineTextAlignment(.leading)
        }
    }
}
