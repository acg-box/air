import AppKit
import SwiftUI

struct DirectPaste: View {
    @Binding var enabled: Bool
    @State private var access = PasteAccess.current
    @State private var requested = false
    @State private var showPath = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(tr("Paste directly")).font(.body).foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if enabled {
                    Label(status, systemImage: access == .unavailable ? "lock.fill" : "checkmark.circle.fill")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(access == .unavailable ? Color.secondary : .green)
                }
                Toggle(tr("Paste directly"), isOn: $enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .accessibilityAction { enabled.toggle() }
            }
            Text(instructions).fixedSize(horizontal: false, vertical: true)
            if enabled && access != .keyboard {
                if showPath {
                    Text(tr("Open System Settings → Privacy & Security → %@.", paneName))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Button(buttonTitle, action: request)
                        .buttonStyle(.link)
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            access = PasteAccess.current
        }
    }

    private var status: String {
        switch access {
        case .unavailable: tr("Permission needed")
        case .selectedApps: tr("Selected apps")
        case .keyboard: tr("Ready")
        }
    }

    private var paneName: String {
        if #available(macOS 27.3, *) { return tr("System & App Protection Override") }
        if #available(macOS 27, *) { return tr("Device Control and Data Access") }
        return tr("Accessibility")
    }

    private var instructions: String {
        if !enabled { return tr("Press Return to copy. Use %@ to paste.", "⌘V") }
        switch access {
        case .keyboard: return tr("Press Return to paste into the last app.")
        case .selectedApps:
            return tr("Return uses Paste in apps you allow. Use %@ if an app doesn’t offer Paste.", "⌘V")
        case .unavailable:
            if #available(macOS 27.3, *) {
                return tr(
                    "In %@, click + → Air → Choose Apps. Until then, Return copies. Paste with %@.",
                    paneName, "⌘V")
            }
            return tr("Enable Air in %@ to paste with Return. Until then, use %@.", paneName, "⌘V")
        }
    }

    private var buttonTitle: String {
        if #available(macOS 27.3, *) { return tr("Choose Apps…") }
        return requested ? tr("Open Privacy Settings…") : tr("Allow Direct Paste…")
    }

    private func request() {
        if #unavailable(macOS 27.3) {
            if !requested {
                requested = true
                _ = CGRequestPostEventAccess()
                access = PasteAccess.current
                return
            }
        }
        let pane =
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
        if let url = URL(string: pane), NSWorkspace.shared.open(url) { return }
        showPath = true
    }
}
