import AppKit
import SwiftUI

@MainActor
final class ShortcutSetupWindow: NSPanel {
    init(preferences: Preferences, finish: @escaping () -> Void) {
        let size = NSSize(width: 558, height: 556)
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        title = tr("Welcome to Air")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        isRestorable = false
        animationBehavior = .none
        hidesOnDeactivate = false
        let content = AirFormHost(rootView: ShortcutSetup(preferences: preferences, finish: finish))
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
    @State private var showingPermissions = false

    init(preferences: Preferences, finish: @escaping () -> Void) {
        self.preferences = preferences
        self.finish = finish
        _saveHistory = State(initialValue: preferences.clipboardEnabled)
        _directPaste = State(initialValue: preferences.directPasteEnabled)
    }

    var body: some View {
        VStack(spacing: 14) {
            ScrollView {
                options.padding(.horizontal, 26)
            }
            .scrollBounceBehavior(.basedOnSize)

            HStack {
                Button(tr("Skip Shortcut")) { complete(nil) }
                    .buttonStyle(.glass)
                    .help(tr("Open Air from the menu bar or Dock. Add a shortcut later in Settings."))
                Spacer()
                Button(tr("Continue")) { complete(proposed) }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(reserved || rejected)
            }
            .controlSize(.regular)
            .padding(.horizontal, 26)
        }
        .padding(.top, 14)
        .padding(.bottom, 22)
        .sheet(isPresented: $showingPermissions) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(tr("Permissions")).font(.settingsTitle)
                    Spacer()
                    Button(tr("Done")) { showingPermissions = false }
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 22)
                .padding(.top, 16)
                PermissionSettings(
                    preferences: preferences,
                    setup: .init(history: saveHistory && preferences.history != nil, paste: directPaste))
            }
            .frame(width: 522, height: 454)
        }
        .onAppear { checkSystem() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            checkSystem()
        }
    }

    private var options: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 54, height: 54)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("Welcome to Air")).font(.settingsTitle)
                    Text(tr("Choose a shortcut and set your preferences.")).font(.settingsNote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 12) {
                Image(systemName: "keyboard")
                    .font(.settingsTitle)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Open Air")).font(.settingsLabel)
                    Text(tr("Click the shortcut to change it."))
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.settingsNote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                CaptureButton(
                    label: tr("Open Air"), shortcut: proposed, manager: preferences.keys,
                    begin: {}, commit: record
                )
                .fixedSize()
                .help(tr("Press a new shortcut. Esc cancels."))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
            .padding(.top, 12)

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
                            problem != nil || reserved ? tr("Shortcut unavailable. %@", message) : message)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { alternatives }
                    VStack(alignment: .leading, spacing: 6) { alternatives }
                }
                .settingsAction()
            }
            .font(.settingsNote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 12)

            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    option(tr("Save clipboard history"), isOn: $saveHistory)
                        .disabled(preferences.history == nil)
                    Text(historySummary)
                    if saveHistory, let history = preferences.history, !history.isPaused,
                        history.hasEnabledTypes,
                        let guidance = history.accessBehavior.historyGuidance
                    {
                        Text(guidance)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Divider()
                DirectPaste(enabled: $directPaste)
                Divider()
                option(tr("Open at login"), isOn: $atLogin)
            }
            .foregroundStyle(.secondary)
            .font(.settingsNote)
            .padding(.horizontal, 16)
            .controlSize(.small)
            .padding(.vertical, 10)
            .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))
            .padding(.top, 12)
            Button(tr("How permissions work"), systemImage: "lock.shield") { showingPermissions = true }
                .settingsAction()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
        }
    }

    @ViewBuilder private var alternatives: some View {
        let other = proposed == .commandSpace ? Hotkey.optionSpace : .commandSpace
        Button(tr("Choose %@", other.displayString)) { choose(other) }
        if rejected {
            Button(tr("Keep %@", proposed.displayString)) { choose(proposed) }
        } else if proposed == .commandSpace || reserved {
            Button(tr("Keyboard Settings…"), action: keyboardSettings)
        }
    }

    private func option(_ label: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(label).font(.settingsLabel).foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Toggle(label, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityAction { isOn.wrappedValue.toggle() }
        }
    }

    private var historySummary: String {
        guard let history = preferences.history else {
            return tr("Clipboard storage is unavailable. Check Air Settings after setup.")
        }
        if !saveHistory { return tr("Air won’t save new copies.") }
        if history.isPaused { return tr("Recording is paused. Resume in Air Settings → Clipboard.") }
        if !history.hasEnabledTypes { return tr("Turn on text, images or file links to save new items.") }
        if ClipboardEntry.Kind.allCases.allSatisfy({ history.captures($0) }),
            history.retentionDays(for: .text) == 30,
            history.retentionDays(for: .image) == 7,
            history.retentionDays(for: .files) == 7
        {
            return tr("On this Mac · Text 30 days · Images and file links 7 days")
        }
        return tr("Air uses your saved content types and retention settings on this Mac.")
    }

    private var message: String {
        if let problem { return problem }
        if proposed == .commandSpace {
            if reserved {
                return tr(
                    "macOS uses %@. Choose another shortcut or turn off Show Spotlight search in Keyboard Shortcuts → Spotlight.",
                    proposed.displayString)
            }
            return tr(
                "Spotlight uses %@ by default. Choose a different shortcut if you want to keep it for Spotlight.",
                proposed.displayString)
        }
        if reserved { return HotkeyError.reserved.localizedDescription }
        return tr("Add more shortcuts in Air Settings → Shortcuts.")
    }

    private func checkSystem() {
        reserved = HotkeyManager.isSystemShortcut(proposed)
        preferences.history?.refreshAccess()
    }

    private func record(_ key: Hotkey?) {
        rejected = true
        guard let key else {
            problem = tr("Choose Skip Shortcut to continue without a shortcut.")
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
        problem = tr("Open System Settings → Keyboard → Keyboard Shortcuts to change the system shortcut.")
    }
}
