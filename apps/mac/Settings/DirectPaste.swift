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
                Text("Paste directly").font(.body).foregroundStyle(Color.primary)
                Spacer()
                if enabled {
                    Label(status, systemImage: access == .unavailable ? "lock.fill" : "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(access == .unavailable ? Color.secondary : .green)
                }
                Toggle("Paste directly", isOn: $enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .accessibilityAction { enabled.toggle() }
            }
            Text(instructions).fixedSize(horizontal: false, vertical: true)
            if enabled && access != .keyboard {
                if showPath {
                    Text("Open System Settings → Privacy & Security → \(paneName).")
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
        case .unavailable: "Permission needed"
        case .selectedApps: "Selected apps"
        case .keyboard: "Ready"
        }
    }

    private var paneName: String {
        if #available(macOS 27.3, *) { return "System & App Protection Override" }
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }

    private var instructions: String {
        if !enabled { return "Press Return to copy. Use ⌘V to paste." }
        switch access {
        case .keyboard: return "Press Return to paste into the last app."
        case .selectedApps:
            return "Return uses Paste in apps you allow. Use ⌘V if an app doesn’t offer Paste."
        case .unavailable:
            if #available(macOS 27.3, *) {
                return
                    "In \(paneName), click + → Air → Choose Apps. Until then, Return copies. Paste with ⌘V."
            }
            return "Enable Air in \(paneName) to paste with Return. Until then, use ⌘V."
        }
    }

    private var buttonTitle: String {
        if #available(macOS 27.3, *) { return "Choose Apps…" }
        return requested ? "Open Privacy Settings…" : "Allow Direct Paste…"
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
