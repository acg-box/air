import SwiftUI

struct SettingsSearchField: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button(tr("Find"), systemImage: "magnifyingglass") { searching = true }
                .keyboardShortcut("f")
                .help(tr("Find  ⌘F"))
            TextField(placeholder, text: $text)
                .accessibilityLabel(Text(placeholder))
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($searching)
                .onExitCommand {
                    if text.isEmpty { searching = false } else { text = "" }
                }
            if !text.isEmpty {
                Button(tr("Clear Search"), systemImage: "xmark.circle.fill") {
                    text = ""
                    searching = true
                }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(.quinary, in: Capsule())
        .overlay {
            Capsule().strokeBorder(
                searching ? Color.accentColor : Color.primary.opacity(0.1),
                lineWidth: searching ? 2 : 1)
        }
    }
}
