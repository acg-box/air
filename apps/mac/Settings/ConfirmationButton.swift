import SwiftUI

func confirmationTitle(_ title: String, required: Bool) -> String {
    guard !required, title.hasSuffix("…") else { return title }
    return title.dropLast().trimmingCharacters(in: .whitespaces)
}

struct ConfirmationButton: View {
    let title: String
    let requiresConfirmation: Bool
    let prompt: String
    let message: String
    let confirmTitle: String
    let action: () -> Void
    @State private var confirming = false

    var body: some View {
        Button(
            confirmationTitle(title, required: requiresConfirmation),
            role: requiresConfirmation ? nil : .destructive
        ) {
            if requiresConfirmation { confirming = true } else { action() }
        }
        .confirmationDialog(prompt, isPresented: $confirming) {
            Button(confirmTitle, role: .destructive) { action() }
        } message: {
            Text(message)
        }
    }
}
