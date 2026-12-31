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
                Text(tr("Paste directly")).font(.settingsLabel).foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if enabled {
                    Label(
                        access.status,
                        systemImage: access == .unavailable ? "lock.fill" : "checkmark.circle.fill"
                    )
                    .font(.settingsLabel)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(access == .unavailable ? Color.secondary : .green)
                }
                Toggle(tr("Paste directly"), isOn: $enabled)
                    .labelsHidden()
                    .toggleStyle(SettingsSwitchStyle())
                    .controlSize(.mini)
                    .accessibilityAction { enabled.toggle() }
            }
            Text(enabled ? access.guidance : tr("Click or press Return to copy. Paste with %@.", "⌘V"))
                .fixedSize(horizontal: false, vertical: true)
            if enabled && access != .keyboard {
                if showPath {
                    Text(tr("Open System Settings → Privacy & Security → %@.", PasteAccess.paneName))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Button(buttonTitle, action: request)
                        .settingsAction()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .font(.settingsNote)
        .foregroundStyle(.secondary)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            access = PasteAccess.current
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
        showPath = !PasteAccess.openSettings()
    }
}
