import AppKit
import SwiftUI

@MainActor
final class ShortcutSetupWindow: NSPanel {
    init(preferences: Preferences, finish: @escaping () -> Void) {
        let size = NSSize(width: 480, height: 564)
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        title = "Welcome to Air"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        isRestorable = false
        animationBehavior = .none
        hidesOnDeactivate = false
        let content = NSHostingView(rootView: ShortcutSetup(preferences: preferences, finish: finish))
        content.sizingOptions = []
        contentView = content
        setContentSize(size)
        center()
    }
}

private struct ShortcutSetup: View {
    let preferences: Preferences
    let finish: () -> Void
    @State private var proposed = Hotkey.commandSpace
    @State private var reserved = false
    @State private var problem: String?
    @State private var rejected = false
    @State private var saveHistory: Bool
    @State private var directPaste: Bool
    @State private var atLogin = true

    init(preferences: Preferences, finish: @escaping () -> Void) {
        self.preferences = preferences
        self.finish = finish
        _saveHistory = State(initialValue: preferences.clipboardEnabled)
        _directPaste = State(initialValue: preferences.directPasteEnabled)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 68, height: 68)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Welcome to Air").font(.title.weight(.bold))
                    Text("Choose a shortcut and set your preferences.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 12) {
                Image(systemName: "keyboard")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open Air").fontWeight(.medium)
                    Text("Click the shortcut to change it.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                CaptureButton(
                    label: "Open Air", shortcut: proposed, manager: preferences.keys,
                    begin: {}, commit: record
                )
                .frame(width: 124, height: 30)
                .help("Press a new shortcut. Esc cancels.")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
            .padding(.top, 16)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if problem != nil || reserved {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            .accessibilityHidden(true)
                    }
                    Text(message)
                        .foregroundStyle(problem != nil || reserved ? Color.primary : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(
                            problem != nil || reserved ? "Shortcut unavailable. " + message : message)
                }
                HStack(spacing: 16) {
                    let other = proposed == .commandSpace ? Hotkey.optionSpace : .commandSpace
                    Button("Choose \(other.displayString)") { choose(other) }
                    if rejected {
                        Button("Keep \(proposed.displayString)") { choose(proposed) }
                    } else if proposed == .commandSpace || reserved {
                        Button("Keyboard Settings…", action: keyboardSettings)
                    }
                }
                .buttonStyle(.link)
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 12)

            VStack(alignment: .leading, spacing: 11) {
                VStack(alignment: .leading, spacing: 4) {
                    option("Save clipboard history", isOn: $saveHistory)
                        .disabled(preferences.history == nil)
                    Text(historySummary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Divider()
                DirectPaste(enabled: $directPaste)
                Divider()
                option("Open at login", isOn: $atLogin)
            }
            .foregroundStyle(.secondary)
            .font(.callout)
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))
            .padding(.top, 18)

            Spacer(minLength: 14)
            HStack {
                Button("Skip Shortcut") { complete(nil) }
                    .buttonStyle(.glass)
                    .help("Open Air from the menu bar or Dock. Add a shortcut later in Settings.")
                Spacer()
                Button("Continue") { complete(proposed) }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(reserved || rejected)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 26)
        .padding(.top, 14)
        .padding(.bottom, 22)
        .onAppear { checkSystem() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            checkSystem()
        }
    }

    private func option(_ label: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(label).font(.body).foregroundStyle(Color.primary)
            Spacer()
            Toggle(label, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityAction { isOn.wrappedValue.toggle() }
        }
    }

    private var historySummary: String {
        guard let history = preferences.history else {
            return "Clipboard storage is unavailable. Check Air Settings after setup."
        }
        if !saveHistory { return "Air won’t save new copies." }
        if history.isPaused { return "Recording is paused. Resume from the menu bar." }
        if ClipboardEntry.Kind.allCases.allSatisfy({ history.captures($0) }),
            history.retentionDays(for: .text) == 30,
            history.retentionDays(for: .image) == 7,
            history.retentionDays(for: .files) == 7
        {
            return "On this Mac · Text 30 days · Images and file links 7 days"
        }
        return "Air uses your saved content types and retention settings on this Mac."
    }

    private var message: String {
        if let problem { return problem }
        if proposed == .commandSpace {
            if reserved {
                return
                    "macOS uses ⌘Space. Choose another shortcut or turn off Show Spotlight search in Keyboard Shortcuts → Spotlight."
            }
            return
                "Spotlight uses ⌘Space by default. Choose a different shortcut if you want to keep it for Spotlight."
        }
        if reserved { return HotkeyError.reserved.localizedDescription }
        return "Add more shortcuts in Air Settings → Shortcuts."
    }

    private func checkSystem() {
        reserved = HotkeyManager.isSystemShortcut(proposed)
    }

    private func record(_ key: Hotkey?) {
        rejected = true
        guard let key else {
            problem = "Choose Skip Shortcut to continue without a shortcut."
            return
        }
        guard key.isValid else {
            problem = HotkeyError.invalid.localizedDescription
            return
        }
        guard !key.isStandardCommand else {
            problem = HotkeyError.standardCommand.localizedDescription
            return
        }
        choose(key)
    }

    private func choose(_ key: Hotkey) {
        proposed = key
        rejected = false
        problem = nil
        checkSystem()
    }

    private func complete(_ key: Hotkey?) {
        do {
            try preferences.finishSetup(
                shortcut: key, saveHistory: saveHistory, directPaste: directPaste, atLogin: atLogin)
            finish()
        } catch HotkeyError.reserved {
            problem = nil
            reserved = true
        } catch {
            problem = error.localizedDescription
        }
    }

    private func keyboardSettings() {
        let pane = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
        if let url = URL(string: pane), NSWorkspace.shared.open(url) { return }
        problem = "Open System Settings → Keyboard → Keyboard Shortcuts to change the system shortcut."
    }
}
