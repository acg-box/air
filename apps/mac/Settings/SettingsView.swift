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
        case .keywords: tr("Commands")
        case .confirmations: tr("Confirmations")
        case .audio: tr("Devices")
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
        case .keywords: "list.bullet"
        case .confirmations: "checkmark.shield"
        case .audio: "hifispeaker.2"
        case .clipboard: "clipboard"
        }
    }
}

/// The window toolbar receives pointer events above the content area.
struct SettingsToolbar: View {
    @Bindable var preferences: Preferences

    static func install(in window: NSWindow, preferences: Preferences) {
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .right
        let host = NSHostingView(rootView: SettingsToolbar(preferences: preferences))
        host.frame.size = host.fittingSize
        accessory.view = host
        window.addTitlebarAccessoryViewController(accessory)
    }

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            if preferences.settingsTab == .appearance {
                Picker(tr("Mode"), selection: $preferences.appearance) {
                    Text(tr("System")).tag("system")
                    Text(tr("Light")).tag("light")
                    Text(tr("Dark")).tag("dark")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            } else if preferences.settingsTab == .audio {
                Picker(tr("Devices"), selection: $preferences.deviceList) {
                    ForEach(AudioDirection.audio + [.camera], id: \.self) { route in
                        Text(route.title).tag(route)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        .font(.settingsLabel)
        .padding(.trailing, 22)
        .padding(.bottom, 12)
        .frame(width: 328, height: 40)
        .modifier(SettingsSurface(theme: preferences.glass.theme, drawsBackground: false))
        .id(preferences.language)
        .environment(\.locale, AirL10n.locale)
    }
}

struct SettingsView: View {
    @Bindable var preferences: Preferences

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(preferences: preferences)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(preferences.settingsTab.title)
                        .font(.settingsTitle)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                }
                .padding(.horizontal, 28)
                .frame(height: 54)
                GeometryReader { pane in
                    Group {
                        switch preferences.settingsTab {
                        case .general: GeneralSettings(preferences: preferences)
                        case .search: SearchSettings(preferences: preferences)
                        case .appearance: AppearanceSettings(preferences: preferences)
                        case .shortcuts:
                            ShortcutSettings(preferences: preferences, filter: $preferences.shortcutFilter)
                        case .keywords: KeywordSettings(preferences: preferences)
                        case .confirmations: ConfirmationSettings(preferences: preferences)
                        case .audio:
                            AudioSettings(preferences: preferences, direction: preferences.deviceList)
                        case .clipboard: ClipboardSettings(preferences: preferences)
                        case .permissions: PermissionSettings(preferences: preferences)
                        }
                    }
                    .environment(
                        \.keywordColumnWidth,
                        CommandColumns.keyword(for: preferences.keywords, paneWidth: pane.size.width)
                    )
                    .font(.settingsLabel)
                    .controlSize(.regular)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let message = preferences.settingsMessage {
                    HStack {
                        Label(message, systemImage: "info.circle")
                            .font(.settingsNote)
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
        .modifier(SettingsSurface(theme: preferences.glass.theme))
        .id(preferences.language)
        .environment(\.locale, AirL10n.locale)
    }
}

enum SettingsGroup: CaseIterable {
    case launcher, actions, tools, privacy

    var title: String {
        switch self {
        case .launcher: tr("Launcher")
        case .actions: tr("Actions")
        case .tools: tr("Tools")
        case .privacy: tr("Privacy & Security")
        }
    }

    var tabs: [SettingsTab] {
        switch self {
        case .launcher: [.general, .search, .appearance]
        case .actions: [.shortcuts, .keywords]
        case .tools: [.clipboard, .audio]
        case .privacy: [.permissions, .confirmations]
        }
    }
}

private struct SettingsSidebar: View {
    let preferences: Preferences
    @Environment(\.settingsTheme.glyph) private var glyph
    @Environment(\.settingsTheme.accent) private var accent
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hover: SettingsTab?

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 504
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: compact ? 6 : 14) {
                    ForEach(SettingsGroup.allCases, id: \.self) { group in
                        VStack(alignment: .leading, spacing: compact ? 1 : 2) {
                            Text(group.title)
                                .font(.settingsNote.weight(.medium))
                                .foregroundStyle(.primary.opacity(contrast == .increased ? 1 : 0.68))
                                .padding(.leading, 11)
                                .padding(.bottom, compact ? 1 : 3)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(group.tabs, id: \.self) { tab in
                                row(tab, compact: compact)
                            }
                        }
                    }
                }
                .backgroundPreferenceValue(SettingsSelection.Bounds.self) { anchor in
                    GeometryReader { proxy in
                        if let anchor { SettingsSelection(row: proxy[anchor]) }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                Spacer(minLength: 4)
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                    as? String
                {
                    Text(verbatim: "Air  " + version)
                        .font(.settingsNote)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Air " + tr("Version %@", version))
                        .padding(.leading, 11)
                        .padding(.bottom, compact ? 6 : 12)
                }
            }
            .padding(.top, 45)
            .padding(.horizontal, 8)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .frame(width: 180)
        .glassEffect(.regular.tint(accent.opacity(0.065)), in: .rect(cornerRadius: 20))
        .padding(.vertical, 6)
        .padding(.leading, 6)
    }

    private func row(_ tab: SettingsTab, compact: Bool) -> some View {
        let selected = preferences.settingsTab == tab
        return Button {
            preferences.settingsTab = tab
        } label: {
            HStack(spacing: 8) {
                Image(systemName: tab.symbol)
                    .font(.settingsLabel.weight(.medium)).frame(width: 18)
                    .foregroundStyle(selected ? glyph : Color.secondary)
                    .accessibilityHidden(true)
                let title = Text(tab.title)
                    .font(.settingsLabel.weight(selected ? .medium : .regular))
                if tab == .appearance,
                    let palette = preferences.glass.theme.palette(dark: scheme == .dark)
                {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            title.fixedSize()
                            Spacer(minLength: 0)
                            Image(nsImage: palette.swatch)
                                .resizable().frame(width: 18, height: 12)
                                .accessibilityHidden(true)
                        }
                        title.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    title.frame(maxWidth: .infinity, alignment: .leading)
                }
                if tab == .shortcuts && !preferences.conflicts.isEmpty {
                    Image(systemName: "exclamationmark.circle")
                        .accessibilityLabel(tr("Shortcut conflicts"))
                }
            }
            .padding(.horizontal, 11)
            .frame(minHeight: compact ? 26 : 30)
            .background(
                Color.primary.opacity(!selected && hover == tab ? 0.045 : 0),
                in: .rect(cornerRadius: SettingsSelection.cornerRadius)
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
}

private struct GeneralSettings: View {
    @Bindable var preferences: Preferences

    var body: some View {
        SettingsPage {
            Section(tr("Launcher")) {
                ShortcutRow(preferences: preferences, action: .openAir)
                SettingsActionRow {
                    Picker(tr("Language"), selection: $preferences.language) {
                        ForEach(InterfaceLanguage.allCases, id: \.self) { language in
                            Text(language.name).tag(language)
                        }
                    }
                    .labelsHidden().fixedSize()
                } label: {
                    SettingsIconLabel(tr("Language"), "globe")
                }
            }

            PositionSettings(preferences: preferences)

            Section {
                PreferenceToggle(tr("Open at login"), isOn: $preferences.launchAtLogin, symbol: "power")
                if preferences.loginStatus == .requiresApproval {
                    SettingsActionRow {
                        Button(tr("Open Login Items…")) { SMAppService.openSystemSettingsLoginItems() }
                    } label: {
                        Text(tr("Allow Air in Login Items"))
                    }
                }
                PreferenceToggle(
                    tr("Show in Menu Bar"), isOn: $preferences.showInMenuBar, symbol: "menubar.rectangle")
                PreferenceToggle(tr("Show in Dock"), isOn: $preferences.showInDock, symbol: "dock.rectangle")
            } header: {
                Text(tr("Startup & Visibility"))
            } footer: {
                if !preferences.showInMenuBar && !preferences.showInDock {
                    Text(tr("Open Air from Applications, then press ⌘, for Settings."))
                }
            }
        }
        .onAppear { preferences.refreshLoginStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in preferences.refreshLoginStatus()
        }
    }
}

private struct SearchSettings: View {
    @Bindable var preferences: Preferences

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
                    SettingsIconLabel(tr("Visible results"), "list.number")
                }
                PreferenceToggle(
                    tr("Select on hover"), isOn: $preferences.selectsOnHover,
                    symbol: "cursorarrow.motionlines")
                PreferenceToggle(
                    tr("Learn from selections"), isOn: $preferences.learnSearch,
                    symbol: "chart.line.uptrend.xyaxis",
                    detail: tr("Frequently used results move to the top."))
            }
            CommandSection(
                preferences: preferences, ids: ["=", "df", "sp", "ts", "ip", "open", "find", "google"])
            Section {
                SettingsActionRow {
                    ConfirmationButton(
                        title: tr("Reset Learning…"),
                        requiresConfirmation: preferences.confirmations[.resetLearning],
                        prompt: tr("Reset search ranking?"),
                        message: tr(
                            "Air will forget your selections. Your shortcuts and clipboard history stay the same."
                        ),
                        confirmTitle: tr("Reset Learning")
                    ) { preferences.resetLearning() }
                } label: {
                    SettingsIconLabel(tr("Search ranking"), "arrow.counterclockwise")
                }
            }
        }
    }
}
