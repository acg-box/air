import AppKit
import Observation
import ServiceManagement

@MainActor
protocol LoginItem {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItem {}

enum SettingsTab: CaseIterable, Hashable {
    case general, search, appearance, shortcuts, keywords, audio, clipboard, permissions
}

struct ShortcutAction: Identifiable {
    let id: String
    let englishTitle: String
    var title: String { tr(englishTitle) }
    let symbol: String
    let initial: Hotkey?

    static let openAir = Self("search", "Open Air", "magnifyingglass", .commandSpace)

    var isTool: Bool { id != Self.openAir.id && SystemAction(rawValue: id) == nil }
    var showsInMenu: Bool { ["clip", "in", "out", "df", "axe"].contains(id) }

    init(_ id: String, _ title: String, _ symbol: String, _ initial: Hotkey? = nil) {
        self.id = id
        self.englishTitle = title
        self.symbol = symbol
        self.initial = initial
    }
}

@MainActor @Observable
final class Preferences {
    let defaults: UserDefaults
    let pasteboard: NSPasteboard
    let audio: AudioController
    let history: ClipboardHistory?
    let keys: HotkeyManager
    private(set) var needsShortcutSetup = true
    let actions = [
        ShortcutAction.openAir,
        ShortcutAction("clip", "Clipboard History", "clipboard"),
        ShortcutAction("in", "Audio Input", "mic"),
        ShortcutAction("out", "Audio Output", "speaker.wave.2"),
        ShortcutAction("audio", "Audio Devices", "waveform"),
        ShortcutAction("df", "Dictionary", "book"),
        ShortcutAction("axe", "Quit a Process", "xmark.app"),
        ShortcutAction("quit", "Quit an App", "app.dashed"),
        ShortcutAction("=", "Calculator", "plus.forwardslash.minus"),
        ShortcutAction("open", "File Search", "doc.text.magnifyingglass"),
        ShortcutAction("find", "Reveal in Finder", "folder"),
        ShortcutAction("sp", "Spelling", "textformat.abc"),
        ShortcutAction("ts", "Convert Timestamp", "clock"),
        ShortcutAction("ip", "Local IP Addresses", "network"),
        ShortcutAction("google", "Search Google", "globe"),
        ShortcutAction("toggleTheme", "Toggle System Appearance", "circle.lefthalf.filled"),
        ShortcutAction("lightMode", "Light Mode", "sun.max"),
        ShortcutAction("darkMode", "Dark Mode", "moon"),
        ShortcutAction("lockScreen", "Lock Screen", "lock"),
        ShortcutAction("sleep", "Sleep Mac", "powersleep"),
        ShortcutAction("sleepDisplay", "Sleep Displays", "display"),
        ShortcutAction("emptyTrash", "Empty Trash", "trash"),
    ]

    var settingsTab = SettingsTab.general {
        didSet { if settingsTab != .shortcuts { shortcutFilter = ShortcutFilter() } }
    }
    var shortcutFilter = ShortcutFilter()
    var settingsIssue: SettingsIssue?
    var settingsMessage: String? { settingsIssue?.message }
    var conflicts = [String: Error]()
    @ObservationIgnored var onReset: (() -> Void)?
    @ObservationIgnored var onUpdate: (() -> Void)?
    @ObservationIgnored var onLanguageChange: (() -> Void)?
    @ObservationIgnored var onMenuBarChange: (() -> Void)?
    private var shortcuts: [String: Hotkey] = [:]
    private(set) var keywords: CommandKeywords

    var language: InterfaceLanguage {
        didSet {
            guard language != oldValue else { return }
            language.save(to: defaults)
            AirL10n.select(language)
            onUpdate?()
            onLanguageChange?()
        }
    }

    func setKeyword(_ word: String, for id: String) throws {
        let next = try keywords.replacing(id, with: word, actions: keywordActions)
        guard next != keywords else { return }
        keywords = next
        keywords.save(to: defaults)
        onUpdate?()
    }

    func resetKeywords() {
        keywords = .defaults
        keywords.save(to: defaults)
        onUpdate?()
    }

    var learnSearch: Bool {
        didSet {
            guard learnSearch != oldValue else { return }
            defaults.set(learnSearch, forKey: "search.learn")
            onUpdate?()
        }
    }

    var selectsOnHover: Bool {
        didSet { defaults.set(selectsOnHover, forKey: "search.selectsOnHover") }
    }

    static let resultLimits = 7...20
    private static func boundedResultLimit(_ value: Int) -> Int {
        min(max(resultLimits.lowerBound, value), resultLimits.upperBound)
    }

    private var visibleRows: Int
    var resultLimit: Int {
        get { visibleRows }
        set {
            visibleRows = Self.boundedResultLimit(newValue)
            defaults.set(visibleRows, forKey: "search.resultLimit")
        }
    }

    var clipboardEnabled: Bool {
        didSet {
            defaults.set(clipboardEnabled, forKey: "clipboard.enabled")
            if clipboardEnabled { history?.start() } else { history?.stop() }
        }
    }
    var directPasteEnabled: Bool {
        didSet {
            if !directPasteEnabled { history?.cancelPaste() }
            defaults.set(directPasteEnabled, forKey: "clipboard.directPaste")
        }
    }

    var glass: LauncherGlass {
        didSet { glass.save(to: defaults, replacing: oldValue) }
    }

    var position: LauncherPosition {
        didSet { position.save(to: defaults) }
    }

    var appearance: String {
        didSet {
            defaults.set(appearance, forKey: "appearance")
            applyAppearance()
        }
    }
    var showInDock: Bool {
        didSet {
            guard showInDock != oldValue else { return }
            defaults.set(showInDock, forKey: "showInDock")
            NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
        }
    }
    var showInMenuBar: Bool {
        didSet {
            guard showInMenuBar != oldValue else { return }
            defaults.set(showInMenuBar, forKey: "showInMenuBar")
            onMenuBarChange?()
        }
    }

    private var menuIDs: Set<String>?
    var menuTools: [ShortcutAction] {
        actions.filter { $0.isTool && (menuIDs?.contains($0.id) ?? $0.showsInMenu) }
    }

    func setMenuTool(_ action: ShortcutAction, visible: Bool) {
        guard action.isTool else { return }
        var ids = Set(menuTools.map(\.id))
        if visible { ids.insert(action.id) } else { ids.remove(action.id) }
        menuIDs = ids
        defaults.set(ids.sorted(), forKey: "menu.tools")
    }

    func resetMenuTools() {
        menuIDs = nil
        defaults.removeObject(forKey: "menu.tools")
    }
    private let loginItem: any LoginItem
    private(set) var loginStatus: SMAppService.Status
    var launchAtLogin: Bool {
        get { loginStatus == .enabled || loginStatus == .requiresApproval }
        set {
            guard newValue != launchAtLogin else { return }
            do {
                if newValue { try loginItem.register() } else { try loginItem.unregister() }
            } catch {
                settingsIssue = .login(error)
            }
            refreshLoginStatus()
        }
    }

    func refreshLoginStatus() {
        loginStatus = loginItem.status
    }

    func finishSetup(shortcut: Hotkey?, saveHistory: Bool, directPaste: Bool, atLogin: Bool) throws {
        // A failed registration leaves all first-run choices pending.
        try set(shortcut, for: .openAir)
        clipboardEnabled = saveHistory && history != nil
        directPasteEnabled = directPaste
        launchAtLogin = atLogin
    }

    init(
        defaults: UserDefaults = .standard, directory: URL? = nil,
        pasteboard: NSPasteboard = .general, keys: HotkeyManager = HotkeyManager(),
        loginItem: any LoginItem = SMAppService.mainApp, routing: any AudioRouting = CoreAudioRouting()
    ) {
        self.keys = keys
        self.defaults = defaults
        language = InterfaceLanguage(defaults: defaults)
        learnSearch = defaults.object(forKey: "search.learn") as? Bool ?? true
        selectsOnHover = defaults.object(forKey: "search.selectsOnHover") as? Bool ?? true
        let limit = defaults.object(forKey: "search.resultLimit") as? Int ?? Self.resultLimits.lowerBound
        visibleRows = Self.boundedResultLimit(limit)
        self.pasteboard = pasteboard
        audio = AudioController(defaults: defaults, routing: routing)
        do {
            history = try ClipboardHistory(directory: directory, defaults: defaults, pasteboard: pasteboard)
        } catch {
            history = nil
            settingsIssue = .clipboard(error)
        }
        let savedHistory = defaults.object(forKey: "clipboard.enabled") as? Bool
        let newProfile = defaults.data(forKey: "shortcuts") == nil
        clipboardEnabled = (savedHistory ?? newProfile) && history != nil
        directPasteEnabled = defaults.object(forKey: "clipboard.directPaste") as? Bool ?? true
        showInDock = defaults.object(forKey: "showInDock") as? Bool ?? true
        showInMenuBar = defaults.object(forKey: "showInMenuBar") as? Bool ?? true
        menuIDs = (defaults.object(forKey: "menu.tools") as? [String]).map { Set($0) }
        position = LauncherPosition(defaults: defaults)
        keywords = CommandKeywords(defaults: defaults)
        glass = LauncherGlass(defaults: defaults)
        let theme = defaults.string(forKey: "appearance") ?? "system"
        appearance = ["light", "dark"].contains(theme) ? theme : "system"
        self.loginItem = loginItem
        loginStatus = loginItem.status
        if let data = defaults.data(forKey: "shortcuts"),
            let custom = try? JSONDecoder().decode([String: Hotkey].self, from: data)
        {
            // An empty map is a saved choice to use the menu bar only.
            shortcuts = custom
            needsShortcutSetup = false
        } else {
            for action in actions { shortcuts[action.id] = action.initial }
        }
    }

    func applyAppearance() {
        switch appearance {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: NSApp.appearance = nil
        }
        onUpdate?()
    }

    func registerShortcuts() {
        guard !needsShortcutSetup else { return }
        conflicts = [:]
        for action in actions {
            do { try keys.set(shortcuts[action.id], for: action.id) } catch {
                conflicts[action.id] = error
            }
        }
        onUpdate?()
    }

    func shortcut(_ action: ShortcutAction) -> Hotkey? { shortcuts[action.id] }

    func label(_ id: String) -> String {
        !needsShortcutSetup && conflicts[id] == nil ? shortcuts[id]?.displayString ?? "" : ""
    }

    func set(_ key: Hotkey?, for action: ShortcutAction) throws {
        // A reserved combination still belongs to its saved action after a registration conflict.
        if let key, actions.contains(where: { $0.id != action.id && shortcuts[$0.id] == key }) {
            throw HotkeyError.duplicate
        }
        try keys.set(key, for: action.id)
        shortcuts[action.id] = key
        conflicts[action.id] = nil
        save()
        onUpdate?()
    }

    func resetShortcuts() {
        let launch = ShortcutAction.openAir
        guard let preset = launch.initial else { return }
        do {
            try keys.replaceAll(with: preset, for: launch.id)
        } catch {
            settingsIssue = .reset(preset, error)
            return
        }
        shortcuts = [launch.id: preset]
        conflicts.removeAll()
        settingsIssue = nil
        save()
        onUpdate?()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(shortcuts) {
            defaults.set(data, forKey: "shortcuts")
            needsShortcutSetup = false
        }
    }

    func resetLearning() {
        defaults.removeObject(forKey: "learning")
        onReset?()
    }
}
