import SwiftUI

enum Operation {
    case run, copy, pin, delete, undoDelete, reveal, force, cancel, configure, complete
}

struct Hint: Equatable {
    let title: String
    let key: String
    let command: Operation

    init(_ title: String, _ key: String, _ command: Operation) {
        self.title = title
        self.key = key
        self.command = command
    }
}

struct Footer: View {
    var status = ""
    var warning = false
    var hints: [Hint] = []
    var actionsEnabled = true
    var action: (Operation) -> Void = { _ in }

    var isEmpty: Bool { status.isEmpty && hints.isEmpty && !warning }

    var body: some View {
        HStack(spacing: 6) {
            if warning {
                Image(systemName: "exclamationmark.triangle").accessibilityLabel(tr("Warning"))
            }
            Text(status).lineLimit(1).truncationMode(.tail).foregroundStyle(.primary.opacity(0.76))
                .frame(minWidth: status.isEmpty ? 0 : 68, alignment: .leading).help(status)
            Spacer(minLength: 8)
            ViewThatFits(in: .horizontal) {
                actions(showKeys: true)
                actions(showKeys: false)
            }
            .disabled(!actionsEnabled)
            .opacity(actionsEnabled ? 1 : 0.46)
            .animation(LauncherMotion.allowed ? .easeOut(duration: 0.09) : nil, value: actionsEnabled)
            .layoutPriority(1)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 16).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func actions(showKeys: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(hints.indices, id: \.self) { index in
                let hint = hints[index]
                Button {
                    action(hint.command)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(hint.title).minimumScaleFactor(0.9)
                        if showKeys {
                            HStack(spacing: 0) {
                                if hint.key.hasSuffix("↩") {
                                    if hint.key.count > 1 { Text(hint.key.dropLast()) }
                                    Image(systemName: "return").imageScale(.small)
                                } else {
                                    Text(hint.key)
                                }
                            }
                            .foregroundStyle(.primary.opacity(0.7))
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                }
                .accessibilityLabel(hint.title)
                .accessibilityValue(hint.key)
                .help(hint.title + "  " + hint.key)
                .buttonStyle(FooterActionStyle()).fixedSize(horizontal: showKeys, vertical: true)
            }
        }
    }
}

private struct FooterActionStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        configuration.label
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(.primary.opacity(configuration.isPressed ? 0.20 : hovered ? 0.14 : 0.08), in: shape)
            .overlay { shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
            .frame(height: 28)
            .contentShape(.rect)
            .onHover { hovered = $0 }
    }
}
