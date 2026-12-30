import AppKit
import ServiceManagement

private final class SearchDefaults: UserDefaults {
    let storage = MemoryDefaults()
    var paused = false

    override func object(forKey key: String) -> Any? {
        precondition(!paused || key != "learning", "Paused search read the saved ranking.")
        return storage.object(forKey: key)
    }

    override func set(_ value: Any?, forKey key: String) {
        precondition(!paused || key != "learning", "Paused search changed the saved ranking.")
        storage.set(value, forKey: key)
    }

    override func removeObject(forKey key: String) { storage.removeObject(forKey: key) }
}

private struct SearchLoginItem: LoginItem {
    let status = SMAppService.Status.notRegistered
    func register() { preconditionFailure() }
    func unregister() { preconditionFailure() }
}

@MainActor func testSearchPreferences() {
    let defaults = SearchDefaults()
    let directory = URL.temporaryDirectory.appending(path: "AirSearch-\(UUID())")
    let board = NSPasteboard.withUniqueName()
    defer {
        board.releaseGlobally()
        try? FileManager.default.removeItem(at: directory)
    }
    let apps = (1...24).map { number in
        let name = "Example \(number)"
        return CatalogApp(
            id: name, name: name, aliases: [], url: directory.appending(path: name + ".app"),
            bundleID: nil, isRunning: false)
    }
    func open() -> (Preferences, Commands) {
        let preferences = Preferences(
            defaults: defaults, directory: directory, pasteboard: board,
            loginItem: SearchLoginItem(), routing: TestAudioRouting())
        let commands = Commands(preferences: preferences)
        preferences.onUpdate = { [weak commands] in commands?.update(apps) }
        preferences.onReset = preferences.onUpdate
        commands.update(apps)
        return (preferences, commands)
    }

    let (preferences, commands) = open()
    precondition(preferences.learnSearch && preferences.selectsOnHover && preferences.resultLimit == 7)
    for (old, expected) in [(5, 7), (6, 7), (8, 8), (9, 9), (500, 20)] {
        defaults.set(old, forKey: "search.resultLimit")
        precondition(open().0.resultLimit == expected)
    }
    let stockApps = ["finder", "Safari", "systempreferences", "Terminal"].map { name in
        CatalogApp(
            id: name, name: name, aliases: [], url: directory.appending(path: name + ".app"),
            bundleID: "com.apple." + name, isRunning: false)
    }
    precondition(Preferences.resultLimits == 7...20)
    for inventory in [[], stockApps] {
        commands.update(inventory)
        for limit in Preferences.resultLimits {
            preferences.resultLimit = limit
            let home = commands.results(for: .parse(""))
            precondition(home.count == limit && Set(home.map(\.id)).count == limit)
            for item in home {
                if case .system(let action) = item.action { precondition(action == .toggleTheme) }
            }
        }
    }
    precondition(commands.results(for: .parse(""))[8].id == "df")
    testAppPrefixes(commands, preferences: preferences, directory: directory)
    preferences.resetLearning()
    preferences.resultLimit = 7
    commands.update(apps)
    let original = commands.results(for: .parse("")).map(\.id)
    for app in apps {
        let row = commands.results(for: .parse(app.name)).first!
        precondition(row.id == "app." + app.id && commands.remember(row))
    }
    commands.update(apps)
    let ranked = commands.results(for: .parse("")).map(\.id)
    precondition(ranked.count == 7 && ranked.allSatisfy { $0.hasPrefix("app.") })
    preferences.resultLimit = 0
    precondition(preferences.resultLimit == 7 && commands.results(for: .parse("")).count == 7)
    precondition(
        commands.results(for: .parse("Example")).filter { $0.id.hasPrefix("app.") }.count == apps.count)
    preferences.resultLimit = 200
    let expanded = commands.results(for: .parse(""))
    precondition(preferences.resultLimit == 20 && expanded.count == 20)
    precondition(expanded.allSatisfy { $0.id.hasPrefix("app.") })
    preferences.resultLimit = 16
    preferences.selectsOnHover = false

    let saved = defaults.storage.data(forKey: "learning")
    precondition(saved != nil)
    defaults.paused = true
    preferences.learnSearch = false
    let unlearned = commands.results(for: .parse(""))
    precondition(unlearned.count == 16 && unlearned.prefix(7).map(\.id) == original)
    precondition(!commands.remember(commands.results(for: .parse(apps[0].name))[0]))
    let (restored, reopened) = open()
    precondition(!restored.learnSearch && !restored.selectsOnHover && restored.resultLimit == 16)
    restored.resultLimit = 7
    precondition(reopened.results(for: .parse("")).map(\.id) == original)
    precondition(defaults.storage.data(forKey: "learning") == saved)

    defaults.paused = false
    restored.learnSearch = true
    precondition(reopened.results(for: .parse("")).map(\.id) == ranked)
    defaults.paused = true
    restored.learnSearch = false
    restored.resetLearning()
    precondition(defaults.storage.data(forKey: "learning") == nil)
    defaults.paused = false
    restored.learnSearch = true
    precondition(reopened.results(for: .parse("")).map(\.id) == original)
}

@MainActor private func testAppPrefixes(_ commands: Commands, preferences: Preferences, directory: URL) {
    let voice = CatalogApp(
        id: "voice", name: "VoiceOver Utility", aliases: ["旁白实用工具"],
        url: directory.appending(path: "VoiceOver Utility.app"), bundleID: nil, isRunning: false,
        pinyin: ["pangbaishiyonggongju", "pbsygj"])
    for label in ["Passwords", "密码", "密碼"] {
        preferences.resetLearning()
        let passwords = CatalogApp(
            id: "passwords", name: label, aliases: label == "Passwords" ? [] : ["Passwords"],
            url: directory.appending(path: "Passwords.app"), bundleID: nil, isRunning: false)
        commands.update([passwords, voice])
        guard let clipboard = commands.results(for: .parse("")).first else { preconditionFailure() }
        precondition(clipboard.id == "clip")
        for _ in 0..<10 { precondition(commands.remember(clipboard)) }
        commands.update([passwords, voice])
        precondition(Query.parse("pang").matches.first == "app.voice")
        precondition(Query.parse("pbsy").matches.first == "app.voice")
        precondition(Query.parse("旁白").matches.first == "app.voice")
        precondition(Query.parse("pas").matches == ["app.passwords"])
        for query in ["pa", "pas", "PAS", "pass", "password"] {
            let results = commands.results(for: .parse(query))
            precondition(results.first?.id == "app.passwords", query)
            precondition(!results.contains { $0.id == "clip" })
        }
        precondition(!Query.parse("paste").matches.contains("clip"))
        precondition(Query.parse("clip").scope == "clipboard")
        precondition(commands.results(for: .parse("")).first?.id == "clip")
    }
}
