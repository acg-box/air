import AppKit
import SwiftUI

@MainActor enum Feedback: Equatable {
    case manualPaste
    case pastePermission(String)
    case automationPermission(AutomationTarget)
    case error(String)

    static func pasteFailure(_ failure: PasteFailure) -> Self {
        switch failure {
        case .permission(let name): .pastePermission(name)
        case .lostFocus: .error(tr("Copied. Return to the intended field before pasting."))
        case .unavailable: .manualPaste
        case .unconfirmed: .error(tr("Paste not confirmed. Check the app before trying again."))
        }
    }

    var duration: Duration {
        switch self {
        case .manualPaste: .seconds(2)
        case .pastePermission, .automationPermission: .seconds(8)
        case .error: .seconds(5)
        }
    }

    private var message: String {
        switch self {
        case .manualPaste: tr("Couldn’t paste. Press Command V.")
        case .error(let message): message
        case .pastePermission(let app): tr("Copied. Use ⌘V in %@.", app)
        case .automationPermission(let target): tr("Allow Air to control %@.", target.name)
        }
    }

    var announcement: String {
        let path = tr("Open Air Settings → Permissions.")
        switch self {
        case .pastePermission(let app):
            return [message, tr("Allow Air to paste in %@.", app), path].joined(separator: " ")
        case .automationPermission: return message + " " + path
        default: return message
        }
    }

    private var hasAction: Bool {
        switch self {
        case .pastePermission, .automationPermission: true
        case .error, .manualPaste: false
        }
    }

    private func content(settings: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: hasAction ? "lock" : "exclamationmark.triangle")
                .foregroundStyle(.secondary).accessibilityHidden(true)
            if self == .manualPaste {
                Text(tr("Couldn’t paste. Press %@.", "⌘V")).accessibilityLabel(announcement)
            } else {
                Text(message).lineLimit(4).fixedSize(horizontal: false, vertical: true)
            }
            if hasAction {
                Button(tr("Settings → Permissions"), action: settings).controlSize(.small).fixedSize()
                    .help(tr("Open Air Settings → Permissions."))
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .contain)
    }

    func panel(in screen: NSRect, settings: @escaping () -> Void = {}) -> NSPanel {
        // A zero-width fitting proposal can measure a wrapped message one letter per line.
        let content = NSHostingController(rootView: content(settings: settings))
        content.sizingOptions = []
        let size = content.sizeThatFits(in: NSSize(width: min(368, screen.width - 32), height: screen.height))
        let rect = NSRect(
            x: floor(screen.midX - size.width / 2), y: screen.minY + 44,
            width: ceil(size.width), height: ceil(size.height))
        let panel = NSPanel(
            contentRect: rect,
            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentViewController = content
        panel.setFrame(rect, display: false)
        panel.isOpaque = false
        panel.ignoresMouseEvents = !hasAction
        panel.backgroundColor = .clear
        panel.animationBehavior = .none
        return panel
    }
}
