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
    case general, appearance, shortcuts, audio, clipboard
}

struct ShortcutAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let initial: Hotkey?

    static let openAir = Self("search", "Open Air", "magnifyingglass", .commandSpace)

    init(_ id: String, _ title: String, _ symbol: String, _ initial: Hotkey? = nil) {
        self.id = id
        self.title = title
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
        ShortcutAction("df", "Dictionary", "book"),
        ShortcutAction("axe", "Quit a Process", "xmark.app"),
        ShortcutAction("=", "Calculator", "plus.forwardslash.minus"),
        ShortcutAction("open", "File Search", "folder"),
        ShortcutAction("sp", "Spelling", "textformat.abc"),
        ShortcutAction("toggleTheme", "Toggle System Appearance", "circle.lefthalf.filled"),
        ShortcutAction("lightMode", "Light Mode", "sun.max"),
        ShortcutAction("darkMode", "Dark Mode", "moon"),
        ShortcutAction("lockScreen", "Lock Screen", "lock"),
        ShortcutAction("sleep", "Sleep Mac", "powersleep"),
        ShortcutAction("sleepDisplay", "Sleep Displays", "display"),
        ShortcutAction("emptyTrash", "Empty Trash", "trash"),
    ]

    var settingsTab = SettingsTab.general
    var settingsMessage: String?
    var conflicts = [String: String]()
    @ObservationIgnored var onReset: (() -> Void)?
    @ObservationIgnored var onUpdate: (() -> Void)?
    private var shortcuts: [String: Hotkey] = [:]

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

    var appearance: String {
        didSet {
            defaults.set(appearance, forKey: "appearance")
            applyAppearance()
        }
    }
    var showInDock: Bool {
        didSet {
            defaults.set(showInDock, forKey: "showInDock")
            NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
        }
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
                settingsMessage =
                    "Couldn’t change login items. Move Air to Applications and try again. \(error.localizedDescription)"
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
        self.pasteboard = pasteboard
        audio = AudioController(defaults: defaults, routing: routing)
        do {
            history = try ClipboardHistory(directory: directory, defaults: defaults, pasteboard: pasteboard)
        } catch {
            history = nil
            settingsMessage = "Can’t open clipboard history. \(error.localizedDescription)"
        }
        let savedHistory = defaults.object(forKey: "clipboard.enabled") as? Bool
        let newProfile = defaults.data(forKey: "shortcuts") == nil
        clipboardEnabled = (savedHistory ?? newProfile) && history != nil
        directPasteEnabled = defaults.object(forKey: "clipboard.directPaste") as? Bool ?? true
        showInDock = defaults.object(forKey: "showInDock") as? Bool ?? true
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
                conflicts[action.id] = error.localizedDescription
            }
        }
        onUpdate?()
    }

    func shortcut(_ action: ShortcutAction) -> Hotkey? { shortcuts[action.id] }

    func label(_ id: String) -> String {
        !needsShortcutSetup && conflicts[id] == nil ? shortcuts[id]?.displayString ?? "" : ""
    }

    func set(_ key: Hotkey?, for action: ShortcutAction) throws {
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
            settingsMessage =
                "Shortcuts unchanged. Couldn’t use \(preset.displayString). \(error.localizedDescription)"
            return
        }
        shortcuts = [launch.id: preset]
        conflicts.removeAll()
        settingsMessage = nil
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
