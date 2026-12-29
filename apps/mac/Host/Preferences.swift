import AppKit
import Carbon.HIToolbox
import Observation
import ServiceManagement

enum SettingsTab: Hashable {
    case general, shortcuts, audio, clipboard
}

struct ShortcutAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let initial: Hotkey?

    init(
        _ id: String, _ title: String, _ symbol: String, _ key: Int? = nil,
        _ modifiers: NSEvent.ModifierFlags = [.control, .option]
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        initial = key.map { Hotkey(keyCode: UInt16($0), modifiers: modifiers) }
    }
}

@MainActor @Observable
final class Preferences {
    let defaults: UserDefaults
    let pasteboard: NSPasteboard
    let audio: AudioController
    let history: ClipboardHistory?
    let keys = HotkeyManager()
    let actions = [
        ShortcutAction("search", "Open Air", "magnifyingglass", kVK_Space, .option),
        ShortcutAction("clip", "Clipboard History", "clipboard", kVK_ANSI_V),
        ShortcutAction("in", "Audio Input", "mic", kVK_ANSI_I),
        ShortcutAction("out", "Audio Output", "speaker.wave.2", kVK_ANSI_O),
        ShortcutAction("df", "Dictionary", "book", kVK_ANSI_D),
        ShortcutAction("axe", "Quit a Process", "xmark.app", kVK_ANSI_K),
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
    func alternate(for action: ShortcutAction) -> Hotkey? {
        switch action.id {
        case "search": Hotkey(keyCode: UInt16(kVK_Space), modifiers: .command)
        case "clip": Hotkey(keyCode: UInt16(kVK_ANSI_C), modifiers: [.shift, .command])
        default: nil
        }
    }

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
    private var loginEnabled: Bool
    var launchAtLogin: Bool {
        get { loginEnabled }
        set {
            let service = SMAppService.mainApp
            do {
                if newValue { try service.register() } else { try service.unregister() }
                settingsMessage =
                    service.status == .requiresApproval
                    ? "Allow Air in System Settings → General → Login Items & Extensions." : nil
            } catch {
                settingsMessage =
                    "Couldn’t change login items. Move Air to Applications and try again. \(error.localizedDescription)"
            }
            loginEnabled = service.status == .enabled || service.status == .requiresApproval
        }
    }

    init(defaults: UserDefaults = .standard, directory: URL? = nil, pasteboard: NSPasteboard = .general) {
        self.defaults = defaults
        self.pasteboard = pasteboard
        audio = AudioController(defaults: defaults)
        do {
            history = try ClipboardHistory(directory: directory, defaults: defaults, pasteboard: pasteboard)
        } catch {
            history = nil
            settingsMessage = "Can’t open clipboard history. \(error.localizedDescription)"
        }
        clipboardEnabled = defaults.bool(forKey: "clipboard.enabled") && history != nil
        showInDock = defaults.object(forKey: "showInDock") as? Bool ?? true
        appearance = defaults.string(forKey: "appearance") ?? "system"
        let status = SMAppService.mainApp.status
        loginEnabled = status == .enabled || status == .requiresApproval
        if let data = defaults.data(forKey: "shortcuts"),
            let custom = try? JSONDecoder().decode([String: Hotkey].self, from: data)
        {
            shortcuts = custom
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
        conflicts[id] == nil ? shortcuts[id]?.displayString ?? "" : ""
    }

    func set(_ key: Hotkey?, for action: ShortcutAction) throws {
        try keys.set(key, for: action.id)
        shortcuts[action.id] = key
        conflicts[action.id] = nil
        save()
        onUpdate?()
    }

    func resetShortcuts() {
        for action in actions {
            try? keys.set(nil, for: action.id)
            shortcuts[action.id] = action.initial
        }
        save()
        registerShortcuts()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(shortcuts) { defaults.set(data, forKey: "shortcuts") }
    }

    func resetLearning() {
        defaults.removeObject(forKey: "learning")
        onReset?()
    }
}
