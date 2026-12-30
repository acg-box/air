import AppKit

extension NativeTests {
    @MainActor static func testCommandSwitches() throws {
        let directory = URL.temporaryDirectory.appending(path: "AirCommands-\(UUID())")
        let board = NSPasteboard.withUniqueName()
        let defaults = MemoryDefaults()
        let preferences = Preferences(defaults: defaults, directory: directory, pasteboard: board)
        let launcher = Launcher(preferences)
        defer {
            launcher.hide()
            launcher.panel.results.stop()
            preferences.history?.stop()
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
        launcher.index()
        testSearchNames(preferences)
        try testDictionaryKeyword(launcher)
        testDisabledResults(launcher)

        for action in preferences.keywordActions {
            preferences.setCommandEnabled(false, for: action.id)
        }
        preferences.setCommandEnabled(false, for: "search")
        preferences.resetKeywords()
        precondition(preferences.activeCommands.isEmpty && preferences.isCommandEnabled("search"))
        precondition(preferences.keywords == .defaults)
        precondition(CommandKeywords.disabledIDs(in: defaults) == Set(preferences.keywords.table.keys))
        let disabled = preferences.disabledCommands
        for action in preferences.keywordActions {
            for input in [action.title, action.launcherTitle, preferences.keywords[action.id]] {
                let query = Query.parse(input)
                precondition(query.scope == "all" && disabled.isDisjoint(with: query.matches), input)
            }
        }
        let home = launcher.commands.results(for: .parse(""))
        precondition(!home.isEmpty && disabled.isDisjoint(with: home.map(\.id)))
        precondition(Query.parse("Air Settings").matches.first == "settings")
        for action in preferences.keywordActions {
            preferences.setCommandEnabled(true, for: action.id)
        }
        precondition(preferences.activeCommands.count == 21)
        precondition(defaults.object(forKey: CommandKeywords.disabledKey) == nil)
        precondition(Query.parse("define air").scope == "dictionary")
    }

    @MainActor private static func testSearchNames(_ preferences: Preferences) {
        let removed = [
            "in": ["microphone", "sound input"], "out": ["speakers", "sound output"],
            "audio": ["sound"], "axe": ["axe", "processes", "force quit"], "quit": ["running apps"],
            "=": ["math"], "find": ["show in finder"], "google": ["web search"],
            "ts": ["unix"], "ip": ["network"], "sleepDisplay": ["screen off"],
            "toggleTheme": ["theme"], "lightMode": ["light theme"], "darkMode": ["dark theme"],
            "settings": ["preferences"], "appearanceSettings": ["glass", "liquid glass", "tint"],
            "shortcuts": ["hotkeys", "keys"], "keywords": ["prefixes"],
            "permissions": ["privacy", "accessibility", "automation"],
            "searchSettings": ["ranking", "results"],
        ]
        for (id, names) in removed {
            for name in names {
                let query = Query.parse(name)
                precondition(query.scope == "all" && !query.matches.contains(id), name)
                if let action = preferences.actions.first(where: { $0.id == id }) {
                    precondition(!ShortcutFilter(text: name).matches(action, shortcut: nil), name)
                }
            }
        }
        for action in preferences.actions {
            let labels = [
                action.title, action.englishTitle, action.launcherTitle, action.englishLauncherTitle,
            ]
            precondition(Set(action.alternateTitles) == Set(labels).subtracting([action.launcherTitle]))
        }
        precondition(Query.parse("trash").matches.contains("emptyTrash"))
        precondition(Query.parse("appearance").matches.first == "appearanceSettings")
    }

    @MainActor private static func testDictionaryKeyword(_ launcher: Launcher) throws {
        let prefs = launcher.preferences
        precondition(Query.parse("df apple").scope == "all")
        try prefs.setKeyword("df", for: "df")
        precondition(Query.parse("df apple").scope == "dictionary")
        precondition(Query.parse("define apple").scope == "all")
        launcher.shown = true
        launcher.enter("df apple")
        precondition(launcher.query.scope == "dictionary")
        prefs.setCommandEnabled(false, for: "df")
        precondition(launcher.query.scope == "all" && launcher.pending?.isCancelled != false)
        precondition(!launcher.rows.contains { ["dictionary", "df", "define"].contains($0.id) })
        precondition(
            Query.parse("define apple").scope == "all" && Query.parse("spell apple").scope == "spelling")
        launcher.hide()
        launcher.present("df")
        precondition(!launcher.shown)
        try prefs.setKeyword("df", for: "sp")
        precondition(Query.parse("df apple").scope == "spelling")
        precondition(CommandKeywords(defaults: prefs.defaults) == prefs.keywords)
        prefs.setCommandEnabled(true, for: "df")
        precondition(!prefs.isCommandEnabled("df") && prefs.settingsMessage?.contains("Spelling") == true)
        try prefs.setKeyword("spell", for: "sp")
        prefs.setCommandEnabled(true, for: "df")
        precondition(prefs.settingsMessage == nil && Query.parse("df apple").scope == "dictionary")
        prefs.resetKeywords()
    }

    @MainActor private static func testDisabledResults(_ launcher: Launcher) {
        let prefs = launcher.preferences
        launcher.shown = true
        launcher.enter("empty")
        launcher.execute(.run)
        precondition(launcher.confirmation?.item.id == "emptyTrash")
        prefs.setCommandEnabled(false, for: "emptyTrash")
        launcher.confirmEmptyTrash()
        precondition(launcher.confirmation == nil && !launcher.rows.contains { $0.id == "emptyTrash" })
        for text in ["em", "empty", "Empty Trash", "trash"] {
            precondition(!Query.parse(text).matches.contains("emptyTrash"))
        }
        prefs.setCommandEnabled(false, for: "google")
        launcher.enter("google swift")
        precondition(launcher.query.scope == "all" && !launcher.rows.contains { $0.id == "web" })
        launcher.enter("example.org")
        precondition(launcher.rows.first?.id == "url")
        prefs.setCommandEnabled(false, for: "=")
        for term in ["2+2", "=1/0", "＝", "="] {
            launcher.enter(term)
            precondition(launcher.query.value == nil && launcher.query.error == nil)
            precondition(launcher.query.scope == "all")
            precondition(!launcher.rows.contains { ["note", "answer", "="].contains($0.id) })
        }
        prefs.setCommandEnabled(false, for: "open")
        precondition(Query.parse("~/Downloads").scope == "all" && Query.parse("find air").scope == "reveal")
        launcher.hide()
    }
}
