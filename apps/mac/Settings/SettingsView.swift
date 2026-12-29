import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: Preferences

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $preferences.settingsTab) {
                Tab("General", systemImage: "gearshape", value: SettingsTab.general) {
                    GeneralSettings(preferences: preferences)
                }
                Tab("Shortcuts", systemImage: "keyboard", value: SettingsTab.shortcuts) {
                    ShortcutSettings(preferences: preferences)
                }
                .badge(preferences.conflicts.count)
                Tab("Audio", systemImage: "waveform", value: SettingsTab.audio) {
                    AudioSettings(audio: preferences.audio)
                }
                Tab("Clipboard", systemImage: "clipboard", value: SettingsTab.clipboard) {
                    ClipboardSettings(preferences: preferences)
                }
            }
            .formStyle(.grouped)
            .toggleStyle(.switch)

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
                .padding(.vertical, 10)
            }
        }
        .frame(minWidth: 550, idealWidth: 590, minHeight: 420, idealHeight: 500)
    }
}

private struct GeneralSettings: View {
    @Bindable var preferences: Preferences
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable()
                        .frame(width: 48, height: 48)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Air").font(.title2.weight(.semibold))
                        if let version = Bundle.main.object(
                            forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                        {
                            Text("Version \(version)").foregroundStyle(.secondary)
                        }
                    }
                }
                Picker("Appearance", selection: $preferences.appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 300)
            } footer: {
                Text("This setting changes the appearance of Air only.")
            }

            Section {
                Toggle("Open at login", isOn: $preferences.launchAtLogin)
                Toggle("Show in Dock", isOn: $preferences.showInDock)
            }

            Section {
                LabeledContent("Search ranking") {
                    Button("Reset Learning…") { confirmReset = true }
                        .confirmationDialog("Reset search ranking?", isPresented: $confirmReset) {
                            Button("Reset Learning", role: .destructive) { preferences.resetLearning() }
                        } message: {
                            Text(
                                "Air will forget which results you selected. Your shortcuts and clipboard history will stay the same."
                            )
                        }
                }
            } footer: {
                Text("Air moves the results you use most often to the top.")
            }
        }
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
                ForEach(preferences.actions) { action in
                    LabeledContent {
                        if let preset = preferences.alternate(for: action),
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
                            }.buttonStyle(.borderless).help("Release this shortcut in other apps first.")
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
            } header: {
                Text("Global shortcuts")
            } footer: {
                Text("Click a shortcut to change it. Press Esc to cancel or Delete to clear it.")
            }

            Button("Restore Default Shortcuts…") { confirmReset = true }
                .confirmationDialog("Restore default shortcuts?", isPresented: $confirmReset) {
                    Button("Restore Defaults", role: .destructive) { preferences.resetShortcuts() }
                } message: {
                    Text("This replaces all your custom Air shortcuts.")
                }
        }
    }
}
