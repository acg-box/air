import AppKit
import SwiftUI

enum Feedback: Equatable, View {
    case manualPaste
    case error(String)

    static func afterRestore(_ result: ClipboardHistory.RestoreResult, requestedPaste: Bool) -> Self? {
        guard requestedPaste, result != .pasting else { return nil }
        return .manualPaste
    }

    var duration: Duration {
        switch self {
        case .manualPaste: .seconds(2)
        case .error: .seconds(5)
        }
    }

    var announcement: String {
        switch self {
        case .manualPaste: tr("Couldn’t paste. Press Command V.")
        case .error(let message): message
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
            switch self {
            case .error(let message): Text(message).fixedSize(horizontal: false, vertical: true)
            case .manualPaste:
                Text(tr("Couldn’t paste. Press %@.", "⌘V")).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(announcement)
    }

    func panel(in screen: NSRect) -> NSPanel {
        // A zero-width fitting proposal can measure a wrapped message one letter per line.
        let content = NSHostingController(rootView: self)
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
        panel.ignoresMouseEvents = true
        panel.backgroundColor = .clear
        panel.animationBehavior = .none
        return panel
    }
}
