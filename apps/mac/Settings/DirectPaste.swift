import AppKit
import SwiftUI

struct DirectPaste: View {
    @Binding var enabled: Bool
    @State private var allowed = CGPreflightPostEventAccess()
    @State private var requested = false
    @State private var showPath = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Paste directly").font(.body).foregroundStyle(Color.primary)
                Spacer()
                if enabled {
                    Label(
                        allowed ? "Ready" : "Permission needed",
                        systemImage: allowed ? "checkmark.circle.fill" : "lock.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(allowed ? Color.green : .secondary)
                }
                Toggle("Paste directly", isOn: $enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .accessibilityAction { enabled.toggle() }
            }
            if enabled && !allowed {
                Text(
                    "Enable Air in Accessibility to paste with Return. Until then, use ⌘V."
                )
                .fixedSize(horizontal: false, vertical: true)
                if showPath {
                    Text("Open System Settings → Privacy & Security → Accessibility.")
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Button(
                        requested ? "Open Accessibility Settings…" : "Allow Direct Paste…", action: request
                    )
                    .buttonStyle(.link)
                    .foregroundStyle(Color.accentColor)
                }
            } else {
                Text(
                    enabled
                        ? "Press Return to paste into the last app."
                        : "Press Return to copy. Use ⌘V to paste.")
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            allowed = CGPreflightPostEventAccess()
        }
    }

    private func request() {
        if !requested {
            requested = true
            allowed = CGRequestPostEventAccess()
            return
        }
        let pane =
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
        if let url = URL(string: pane), NSWorkspace.shared.open(url) { return }
        showPath = true
    }
}
