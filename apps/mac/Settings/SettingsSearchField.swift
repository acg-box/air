import SwiftUI

struct SettingsSearchField: View {
    @Environment(\.settingsTheme.accent) private var accent
    let placeholder: String
    @Binding var text: String
    @FocusState private var searching: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(alignment: .center, spacing: 7) {
            Button {
                searching = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.settingsLabel.weight(.medium))
                    .frame(width: 15, height: 22)
                    .foregroundStyle(.secondary)
            }
            .keyboardShortcut("f")
            .accessibilityLabel(tr("Find"))
            .help(tr("Find  ⌘F"))
            TextField(placeholder, text: $text)
                .accessibilityLabel(Text(placeholder))
                .textFieldStyle(.plain)
                .font(.settingsLabel)
                .autocorrectionDisabled()
                .focused($searching)
                .onExitCommand {
                    if text.isEmpty { searching = false } else { text = "" }
                }
            if !text.isEmpty {
                Button {
                    text = ""
                    searching = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.settingsLabel)
                        .foregroundStyle(.secondary)
                        .frame(width: 15, height: 22)
                }
                .accessibilityLabel(tr("Clear Search"))
                .help(tr("Clear Search"))
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 9)
        .frame(height: 30)
        .background(.primary.opacity(0.055), in: .capsule)
        .overlay {
            let idle = Color.primary.opacity(contrast == .increased ? 0.5 : 0)
            Capsule()
                .strokeBorder(searching ? accent : idle, lineWidth: searching ? 1.5 : 1)
                .allowsHitTesting(false)
        }
        .contentShape(.rect)
        .onTapGesture { searching = true }
    }
}
