import ServiceManagement
import SwiftUI

extension SettingsTab {
    fileprivate var title: String {
        switch self {
        case .general: tr("General")
        case .search: tr("Search")
        case .permissions: tr("Permissions")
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
        case .search: "magnifyingglass"
        case .permissions: "lock.shield"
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
            SettingsSidebar(preferences: preferences)
            VStack(alignment: .leading, spacing: 0) {
                Text(preferences.settingsTab.title)
                    .font(.system(size: 16, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 20)
                    .frame(height: 46)
                Group {
                    switch preferences.settingsTab {
                    case .general: GeneralSettings(preferences: preferences)
                    case .search: SearchSettings(preferences: preferences)
                    case .appearance: AppearanceSettings(preferences: preferences)
                    case .shortcuts:
                        ShortcutSettings(preferences: preferences, filter: $preferences.shortcutFilter)
                    case .keywords: KeywordSettings(preferences: preferences)
                    case .audio: AudioSettings(preferences: preferences)
                    case .clipboard: ClipboardSettings(preferences: preferences)
                    case .permissions: PermissionSettings(preferences: preferences)
                    }
                }
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let message = preferences.settingsMessage {
                    HStack {
                        Label(message, systemImage: "info.circle")
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(tr("Dismiss"), systemImage: "xmark") {
                            preferences.settingsIssue = nil
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                }
            }
            .keyframeAnimator(initialValue: 1.0, trigger: preferences.settingsTab) { page, opacity in
                page.opacity(opacity)
            } keyframes: { _ in
                if LauncherMotion.allowed {
                    MoveKeyframe(0.72)
                    LinearKeyframe(1, duration: 0.1, timingCurve: .easeOut)
                } else {
                    MoveKeyframe(1)
                }
            }
        }
        .id(preferences.language)
        .environment(\.locale, AirL10n.locale)
        .ignoresSafeArea(.container, edges: .top)
    }
}

private struct SettingsSidebar: View {
    let preferences: Preferences
    @State private var hover: SettingsTab?

    var body: some View {
        VStack(spacing: 2) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                if tab == .shortcuts || tab == .audio || tab == .permissions {
                    Divider().padding(.horizontal, 8).padding(.vertical, 5)
                }
                let selected = preferences.settingsTab == tab
                Button {
                    preferences.settingsTab = tab
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 13, weight: .medium)).frame(width: 18)
                            .accessibilityHidden(true)
                        Text(tab.title)
                            .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if tab == .shortcuts && !preferences.conflicts.isEmpty {
                            Image(systemName: "exclamationmark.circle")
                                .accessibilityLabel(tr("Shortcut conflicts"))
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 29)
                    .foregroundStyle(.primary)
                    .background(
                        Color.primary.opacity(!selected && hover == tab ? 0.045 : 0),
                        in: .rect(cornerRadius: 7)
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .anchorPreference(key: SettingsSelection.Bounds.self, value: .bounds) { selected ? $0 : nil }
                .onHover { inside in
                    withAnimation(LauncherMotion.allowed ? .easeOut(duration: 0.08) : nil) {
                        if inside { hover = tab } else if hover == tab { hover = nil }
                    }
                }
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            Spacer(minLength: 6)
            HStack(spacing: 7) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Air").font(.callout.weight(.semibold))
                    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                        as? String
                    {
                        Text(tr("Version %@", version)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 5)
            .padding(.bottom, 10)
        }
        .backgroundPreferenceValue(SettingsSelection.Bounds.self) { anchor in
            GeometryReader { proxy in
                if let anchor {
                    SettingsSelection(row: proxy[anchor])
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .padding(.top, 45)
        .padding(.horizontal, 7)
        .frame(width: 168)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .padding(.vertical, 6)
        .padding(.leading, 6)
    }
}

private struct GeneralSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        SettingsPage {
            Section(tr("Launcher")) {
                ShortcutRow(preferences: preferences, action: .openAir)
                PreferenceToggle(tr("Open at login"), isOn: $preferences.launchAtLogin)
                if preferences.loginStatus == .requiresApproval {
                    SettingsActionRow {
                        Button(tr("Open Login Items…")) { SMAppService.openSystemSettingsLoginItems() }
                    } label: {
                        Text(tr("Allow Air in Login Items"))
                    }
                }
                SettingsActionRow {
                    Picker(tr("Language"), selection: $preferences.language) {
                        ForEach(InterfaceLanguage.allCases, id: \.self) { language in
                            Text(language.name).tag(language)
                        }
                    }
                    .labelsHidden().fixedSize()
                } label: {
                    Text(tr("Language"))
                }
            }

            Section {
                PreferenceToggle(tr("Show in Menu Bar"), isOn: $preferences.showInMenuBar)
                if preferences.showInMenuBar { MenuTools(preferences: preferences) }
                PreferenceToggle(tr("Show in Dock"), isOn: $preferences.showInDock)
            } header: {
                Text(tr("Menu Bar & Dock"))
            } footer: {
                if !preferences.showInMenuBar && !preferences.showInDock {
                    Text(tr("Open Air from Applications, then press ⌘, for Settings."))
                }
            }

            PositionSettings(preferences: preferences)
        }
        .onAppear { preferences.refreshLoginStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in preferences.refreshLoginStatus()
        }
    }
}

private struct SearchSettings: View {
    @Bindable var preferences: Preferences
    @State private var confirmReset = false

    var body: some View {
        SettingsPage {
            Section(tr("Results")) {
                SettingsActionRow {
                    let limits = Preferences.resultLimits
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { Double(preferences.resultLimit) },
                                set: { preferences.resultLimit = Int($0.rounded()) }),
                            in: Double(limits.lowerBound)...Double(limits.upperBound), step: 1
                        ) { Text(tr("Visible results")) }
                        .labelsHidden()
                        .accessibilityValue(String(preferences.resultLimit))
                        Text(preferences.resultLimit, format: .number).monospacedDigit()
                            .frame(width: 22, alignment: .trailing)
                            .accessibilityHidden(true)
                    }
                    .frame(width: 212)
                } label: {
                    Text(tr("Visible results"))
                }
                PreferenceToggle(tr("Select on hover"), isOn: $preferences.selectsOnHover)
                PreferenceToggle(
                    tr("Learn from selections"), isOn: $preferences.learnSearch,
                    detail: tr("Frequently used results move to the top."))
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
                }
            }
            CommandSection(
                preferences: preferences, ids: ["df", "sp", "=", "open", "find", "ts", "ip", "google"])
        }
    }
}

private struct MenuTools: View {
    let preferences: Preferences
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Text(tr("Menu bar tools"))
                    Spacer()
                    Text(tr("%@ selected", String(preferences.menuTools.count)))
                        .font(.callout).foregroundStyle(.secondary)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .frame(minHeight: 24).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? tr("Expanded") : tr("Collapsed"))
            if expanded {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 2),
                    alignment: .leading, spacing: 8
                ) {
                    ForEach(preferences.actions.filter(\.isTool)) { action in
                        Toggle(
                            action.title,
                            isOn: Binding(
                                get: { preferences.menuTools.contains { $0.id == action.id } },
                                set: { preferences.setMenuTool(action, visible: $0) })
                        )
                        .toggleStyle(.checkbox)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button(tr("Restore Defaults")) { preferences.resetMenuTools() }
                    .buttonStyle(.link).padding(.bottom, 4)
            }
        }
    }
}
