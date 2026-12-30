import ServiceManagement
import SwiftUI

extension SettingsTab {
    fileprivate var title: String {
        switch self {
        case .general: "General"
        case .shortcuts: "Shortcuts"
        case .audio: "Audio"
        case .clipboard: "Clipboard"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .general: "gearshape"
        case .shortcuts: "keyboard"
        case .audio: "waveform"
        case .clipboard: "clipboard"
        }
    }
}

struct SettingsView: View {
    let preferences: Preferences

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                Text(preferences.settingsTab.title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 22)
                    .padding(.top, 24)
                    .padding(.bottom, 4)
                Group {
                    switch preferences.settingsTab {
                    case .general: GeneralSettings(preferences: preferences)
                    case .shortcuts: ShortcutSettings(preferences: preferences)
                    case .audio: AudioSettings(audio: preferences.audio)
                    case .clipboard: ClipboardSettings(preferences: preferences)
                    }
                }
                .formStyle(.grouped)
                .toggleStyle(.switch)
                .scrollContentBackground(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let message = preferences.settingsMessage {
                    HStack {
                        Label(message, systemImage: "info.circle")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Dismiss", systemImage: "xmark.circle.fill") {
                            preferences.settingsMessage = nil
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private var sidebar: some View {
        VStack(spacing: 3) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 42, height: 42)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Air").font(.title3.weight(.semibold))
                    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                        as? String
                    {
                        Text("Version \(version)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.leading, 5)
            .padding(.bottom, 18)

            ForEach(SettingsTab.allCases, id: \.self) { tab in
                let selected = preferences.settingsTab == tab
                Button {
                    preferences.settingsTab = tab
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: tab.symbol).font(.body.weight(.medium)).frame(width: 20)
                        Text(tab.title)
                        Spacer()
                        if tab == .shortcuts && !preferences.conflicts.isEmpty {
                            Image(systemName: "exclamationmark.circle.fill")
                                .accessibilityLabel("Shortcut conflicts")
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .foregroundStyle(selected ? Color.white : .primary)
                    .background(selected ? Color.accentColor : .clear, in: .capsule)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            Spacer()
        }
        .padding(.top, 46)
        .padding(.horizontal, 10)
        .frame(width: 182)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
        .padding(.vertical, 4)
        .padding(.leading, 4)
    }
}

private struct GeneralSettings: View {
    @Bindable var preferences: Preferences
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section("Air appearance") {
                HStack(spacing: 16) {
                    appearance("System", value: "system")
                    appearance("Light", value: "light")
                    appearance("Dark", value: "dark")
                }
                .padding(.vertical, 6)
            }

            Section {
                Toggle("Open at login", isOn: $preferences.launchAtLogin)
                if preferences.loginStatus == .requiresApproval {
                    LabeledContent("Allow Air in Login Items") {
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                Toggle("Show in Dock", isOn: $preferences.showInDock)
            } footer: {
                Text("Click the paper plane in the menu bar to open Air. Right-click it for Settings.")
            }

            Section {
                LabeledContent {
                    Button("Reset Learning…") { confirmReset = true }
                        .confirmationDialog("Reset search ranking?", isPresented: $confirmReset) {
                            Button("Reset Learning", role: .destructive) { preferences.resetLearning() }
                        } message: {
                            Text(
                                "Air will forget which results you selected. Your shortcuts and clipboard history will stay the same."
                            )
                        }
                } label: {
                    Text("Search ranking")
                    Text("Frequently used results move to the top.")
                }
            }
        }
        .onAppear { preferences.refreshLoginStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            preferences.refreshLoginStatus()
        }
    }

    private func appearance(_ title: String, value: String) -> some View {
        let selected = preferences.appearance == value
        return Button {
            preferences.appearance = value
        } label: {
            VStack(spacing: 9) {
                ZStack {
                    if value != "dark" { sample(dark: false) }
                    if value != "light" {
                        sample(dark: true)
                            .mask {
                                HStack(spacing: 0) {
                                    if value == "system" { Color.clear }
                                    Color.black
                                }
                            }
                    }
                }
                .frame(height: 74)
                .clipShape(.rect(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 12).inset(by: -3)
                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
                }
                Text(title).fontWeight(selected ? .semibold : .regular)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) appearance")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func sample(dark: Bool) -> some View {
        ZStack {
            LinearGradient(
                colors: dark ? [.indigo.opacity(0.85), .black] : [.cyan.opacity(0.3), .blue.opacity(0.75)],
                startPoint: .topTrailing, endPoint: .bottomLeading)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 8, weight: .semibold))
                    Capsule().frame(width: 29, height: 3)
                    Spacer(minLength: 0)
                }
                Capsule().fill(.blue).frame(height: 8)
            }
            .foregroundStyle(dark ? .white : .black.opacity(0.6))
            .padding(7)
            .background(dark ? .black.opacity(0.65) : .white.opacity(0.9), in: .rect(cornerRadius: 8))
            .padding(.horizontal, 16)
        }
        .accessibilityHidden(true)
    }
}

private struct ShortcutSettings: View {
    let preferences: Preferences
    @State private var confirmReset = false

    var body: some View {
        Form {
            if !preferences.conflicts.isEmpty {
                LabeledContent {
                    Button("Try Again") { preferences.registerShortcuts() }
                } label: {
                    Label("Some shortcuts are unavailable", systemImage: "exclamationmark.triangle")
                    Text("Release them in the other app or choose different keys below.")
                }
            }
            Section {
                shortcut(.openAir)
            } footer: {
                Text(
                    "Click to record. Press Esc to cancel or Delete to clear. All other shortcuts start empty."
                )
            }

            Section("Tools") {
                ForEach(preferences.actions.dropFirst().filter { SystemAction(rawValue: $0.id) == nil }) {
                    action in
                    shortcut(action)
                }
            }

            Section("System") {
                ForEach(preferences.actions.filter { SystemAction(rawValue: $0.id) != nil }) { action in
                    shortcut(action)
                }
            }

            Button("Restore Default Shortcuts…") { confirmReset = true }
                .confirmationDialog("Restore default shortcuts?", isPresented: $confirmReset) {
                    Button("Restore Defaults", role: .destructive) { preferences.resetShortcuts() }
                } message: {
                    Text("Open Air will use ⌘Space. All other global shortcuts will be cleared.")
                }
        }
    }

    private func shortcut(_ action: ShortcutAction) -> some View {
        LabeledContent {
            if let preset = action.initial,
                preset != preferences.shortcut(action)
            {
                Button("Use \(preset.displayString)") {
                    do {
                        try preferences.set(preset, for: action)
                        preferences.settingsMessage = nil
                    } catch {
                        preferences.settingsMessage =
                            "\(preset.displayString) · \(error.localizedDescription)"
                    }
                }.buttonStyle(.link).foregroundStyle(Color.accentColor).help(
                    "Release this shortcut in other apps first.")
            }
            HotkeyRecorder(
                action.title, shortcut: preferences.shortcut(action), manager: preferences.keys
            ) {
                try preferences.set($0, for: action)
            }
        } label: {
            Label(action.title, systemImage: action.symbol)
            if let conflict = preferences.conflicts[action.id] {
                Label(conflict, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
    }
}
