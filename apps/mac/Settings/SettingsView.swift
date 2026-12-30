import ServiceManagement
import SwiftUI

extension SettingsTab {
    fileprivate var title: String {
        switch self {
        case .general: tr("General")
        case .appearance: tr("Appearance")
        case .shortcuts: tr("Shortcuts")
        case .keywords: tr("Keywords")
        case .audio: tr("Audio")
        case .clipboard: tr("Clipboard")
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .shortcuts: "keyboard"
        case .keywords: "tag"
        case .audio: "waveform"
        case .clipboard: "clipboard"
        }
    }
}

struct SettingsView: View {
    @Bindable var preferences: Preferences

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                Text(preferences.settingsTab.title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 20)
                    .frame(height: 20)
                    .padding(.top, 16)
                    .padding(.bottom, 4)
                Group {
                    switch preferences.settingsTab {
                    case .general: GeneralSettings(preferences: preferences)
                    case .appearance: AppearanceSettings(preferences: preferences)
                    case .shortcuts:
                        ShortcutSettings(preferences: preferences, filter: $preferences.shortcutFilter)
                    case .keywords: KeywordSettings(preferences: preferences)
                    case .audio: AudioSettings(preferences: preferences)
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
                        Button(tr("Dismiss"), systemImage: "xmark.circle.fill") {
                            preferences.settingsIssue = nil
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
        .id(preferences.language)
        .environment(\.locale, AirL10n.locale)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var sidebar: some View {
        VStack(spacing: 3) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                let selected = preferences.settingsTab == tab
                Button {
                    preferences.settingsTab = tab
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: tab.symbol).font(.body.weight(.medium)).frame(width: 20)
                        Text(tab.title)
                            .lineLimit(1)
                            .minimumScaleFactor(0.87)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if tab == .shortcuts && !preferences.conflicts.isEmpty {
                            Image(systemName: "exclamationmark.circle.fill")
                                .accessibilityLabel(tr("Shortcut conflicts"))
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .foregroundStyle(.primary)
                    .background(selected ? Color.primary.opacity(0.09) : .clear, in: .rect(cornerRadius: 8))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            Spacer()
            HStack(spacing: 7) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 34, height: 34)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Air").font(.body.weight(.semibold))
                    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                        as? String
                    {
                        Text(tr("Version %@", version)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
        }
        .padding(.top, 56)
        .padding(.horizontal, 8)
        .frame(width: 180)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .padding(.vertical, 6)
        .padding(.leading, 6)
    }
}

struct SettingsActionRow<Actions: View, Label: View>: View {
    @ViewBuilder var actions: Actions
    @ViewBuilder var label: Label

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) { label }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            actions
        }
        .accessibilityElement(children: .contain)
    }
}

private struct GeneralSettings: View {
    @Bindable var preferences: Preferences
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                ShortcutRow(preferences: preferences, action: .openAir)
                Picker(tr("Language"), selection: $preferences.language) {
                    ForEach(InterfaceLanguage.allCases, id: \.self) { language in
                        Text(language.name).tag(language)
                    }
                }
                Toggle(tr("Open at login"), isOn: $preferences.launchAtLogin)
                if preferences.loginStatus == .requiresApproval {
                    LabeledContent(tr("Allow Air in Login Items")) {
                        Button(tr("Open Login Items…")) { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                Toggle(tr("Show in Menu Bar"), isOn: $preferences.showInMenuBar)
                Toggle(tr("Show in Dock"), isOn: $preferences.showInDock)
            } footer: {
                if !preferences.showInMenuBar && !preferences.showInDock {
                    Text(tr("Open Air from Applications, then press ⌘, for Settings."))
                }
            }

            PositionSettings(preferences: preferences)

            Section {
                SettingsActionRow {
                    Button(tr("Reset Learning…")) { confirmReset = true }
                        .confirmationDialog(tr("Reset search ranking?"), isPresented: $confirmReset) {
                            Button(tr("Reset Learning"), role: .destructive) { preferences.resetLearning() }
                        } message: {
                            Text(
                                tr(
                                    "Air will forget your selections. Your shortcuts and clipboard history stay the same."
                                )
                            )
                        }
                } label: {
                    Text(tr("Search ranking"))
                    Text(tr("Frequently used results move to the top."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { preferences.refreshLoginStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            preferences.refreshLoginStatus()
        }
    }
}
