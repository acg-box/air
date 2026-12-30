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
    let apps = (1...9).map { number in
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
    let stockApps = ["finder", "Safari", "systempreferences", "Terminal"].map { name in
        CatalogApp(
            id: name, name: name, aliases: [], url: directory.appending(path: name + ".app"),
            bundleID: "com.apple." + name, isRunning: false)
    }
    commands.update(stockApps)
    for limit in 5...9 {
        preferences.resultLimit = limit
        precondition(commands.results(for: .parse("")).count == limit)
    }
    precondition(commands.results(for: .parse("")).last?.id == "df")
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
    precondition(preferences.resultLimit == 5 && commands.results(for: .parse("")).count == 5)
    precondition(commands.results(for: .parse("Example")).filter { $0.id.hasPrefix("app.") }.count == 9)
    preferences.resultLimit = 20
    precondition(preferences.resultLimit == 9 && commands.results(for: .parse("")).count == 9)
    preferences.resultLimit = 8
    preferences.selectsOnHover = false

    let saved = defaults.storage.data(forKey: "learning")
    precondition(saved != nil)
    defaults.paused = true
    preferences.learnSearch = false
    precondition(commands.results(for: .parse("")).map(\.id) == original)
    precondition(!commands.remember(commands.results(for: .parse(apps[0].name))[0]))
    let (restored, reopened) = open()
    precondition(!restored.learnSearch && !restored.selectsOnHover && restored.resultLimit == 8)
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
