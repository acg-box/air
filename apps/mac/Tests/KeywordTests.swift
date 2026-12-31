import AppKit

extension NativeTests {
    @MainActor static func testKeywords() throws {
        testKeywordStorage()
        let storage = MemoryDefaults()
        let directory = URL.temporaryDirectory.appending(path: "AirKeywords-\(UUID())")
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
        let preferences = Preferences(defaults: storage, directory: directory, pasteboard: board)
        let launcher = Launcher(preferences)
        defer {
            launcher.hide()
            launcher.panel.results.stop()
            preferences.history?.stop()
        }
        launcher.index()
        let defaults = CommandKeywords.defaults
        let longest = try defaults.replacing(
            "df", with: String(repeating: "w", count: 32), actions: preferences.actions)
        let wide = CommandColumns.keyword(for: longest, paneWidth: 654)
        let compact = CommandColumns.keyword(for: longest, paneWidth: 494)
        precondition(wide > compact && compact >= CommandColumns.keyword(for: defaults, paneWidth: 494))
        precondition(Set(defaults.table.keys) == Set(preferences.keywordActions.map(\.id)))
        precondition(preferences.keywords == defaults && defaults.prefix(for: "search").isEmpty)
        precondition(defaults.prefix(for: "df") == "define " && defaults.prefix(for: "=") == "=")
        precondition(defaults.prefix(for: "axe") == "kill ")
        precondition(defaults["sp"] == "spell" && defaults["ts"] == "timestamp")
        precondition(defaults["clip"] == "clip" && defaults["google"] == "google")
        precondition(defaults["emptyTrash"] == "empty" && defaults["search"].isEmpty)
        try testClipboardKeyword(preferences)
        let short = Query.parse("df")
        precondition(short.scope == "all" && short.matches.contains("df"))
        precondition(Query.parse("df apple").scope == "all")
        precondition(Query.parse("查词 apple").scope != "dictionary")
        precondition(Query.parse("em").matches.contains("emptyTrash"))

        for (id, scope, key) in [
            ("df", "dictionary", "lookup"), ("clip", "clipboard", "shelf"),
            ("in", "input", "studio_mic"), ("out", "output", "speaker-2"),
            ("audio", "audio", "sound"), ("open", "files", "launch"),
            ("find", "reveal", "reveal"), ("axe", "processes", "stop"),
            ("quit", "applications", "close"), ("ts", "timestamp", "epoch"),
            ("google", "google", "web"), ("ip", "ip", "network"), ("sp", "spelling", "correct"),
        ] {
            precondition(Query.parse(defaults[id] + " air").scope == scope, id)
            try preferences.setKeyword(" \(key.uppercased())\n", for: id)
            let prefix = preferences.keywords.prefix(for: id)
            precondition(prefix == key + " " && preferences.keywords[id] == key)
            precondition(Query.parse(prefix).scope == scope)
            let custom = Query.parse(key + " 空气")
            precondition(custom.scope == scope && custom.term == "空气")
        }
        precondition(Query.parse("define air").scope != "dictionary")
        let commands = launcher.commands
        let lookup = commands.results(for: .parse("swift")).first { $0.id == "dictionary" }
        guard case .input("lookup swift ")? = lookup?.action else {
            preconditionFailure("Old dictionary prefix")
        }
        guard case .input("shelf ")? = commands.results(for: .parse("")).first?.action else {
            preconditionFailure("Old launcher prefix")
        }
        precondition(commands.results(for: .parse("keywords")).first?.id == "keywords")
        try preferences.setKeyword("calc", for: "=")
        precondition(Query.parse("calc 6*7").value == "42" && Query.parse("=6*7").value == "42")
        precondition(preferences.keywords.prefix(for: "=") == "calc ")
        try preferences.setKeyword(" = ", for: "=")
        precondition(preferences.keywords.prefix(for: "=") == "=")

        let previous = preferences.keywords
        for word in [
            "", "  ", "a b", "a,b", "x，y", "x、y", "STUDIO_MIC", "=", "查词", "eé", "K", "/",
            "123", "_abc", "-abc", "a.b", "abc\0", String(repeating: "a", count: 33),
        ] {
            do {
                try preferences.setKeyword(word, for: "df")
                preconditionFailure("Invalid keywords must leave settings intact")
            } catch let failure as MacActionFailure {
                if word == "STUDIO_MIC",
                    let owner = preferences.keywordActions.first(where: { $0.id == "in" })
                {
                    precondition(failure.message.contains(owner.title))
                }
            }
            precondition(preferences.keywords == previous && Query.parse("lookup air").scope == "dictionary")
        }
        try preferences.setKeyword(String(repeating: "a", count: 32), for: "df")
        try preferences.setKeyword("df", for: "in")
        let owners = preferences.keywordActions.filter {
            ShortcutFilter(text: "df").matches($0, shortcut: nil, keyword: preferences.keywords[$0.id])
        }
        precondition(owners.contains { $0.id == "in" })
        try preferences.setKeyword("zzz", for: "sleep")
        precondition(!SystemAction.sleep.isExplicit("zzz", keywords: preferences.keywords))
        try preferences.setKeyword("empty-test", for: "emptyTrash")
        precondition(commands.results(for: .parse("empty-test")).first?.id == "emptyTrash")
        try preferences.setKeyword("em", for: "emptyTrash")
        let restored = CommandKeywords(defaults: storage)
        precondition(restored == preferences.keywords && restored["in"] == "df")
        precondition(Query.parse("df studio").scope == "input")
        precondition(Query.parse("em").matches.first == "emptyTrash")
        precondition(!SystemAction.sleep.isExplicit("lock") && !SystemAction.lockScreen.isExplicit("sl"))
        precondition(SystemAction.lockScreen.isExplicit(SystemAction.lockScreen.title))
        precondition(SystemAction.sleep.isExplicit("sleep"))
        testSessionConfirmations(launcher)
        testTrashChoice(launcher)
        preferences.resetKeywords()
        precondition(preferences.keywords == defaults && CommandKeywords(defaults: storage) == defaults)
        precondition(storage.object(forKey: "command.keywords") == nil)
        precondition(Query.parse("df air").scope == "all")
        precondition(Query.parse("define air").scope == "dictionary")
    }

    @MainActor private static func testSessionConfirmations(_ launcher: Launcher) {
        let confirmations = launcher.preferences.confirmations
        let original = launcher.performSystem
        defer { launcher.performSystem = original }
        var sent: [SystemAction] = []
        launcher.performSystem = { sent.append($0) }
        let choices: [(SystemAction, ConfirmationRule, String)] = [
            (.lockScreen, .lockScreen, "loc"), (.sleep, .sleep, "sl"),
            (.sleepDisplay, .sleepDisplay, "displaysl"),
        ]
        for (action, rule, partial) in choices {
            func select(_ term: String) {
                launcher.shown = true
                launcher.enter(term)
                guard let index = launcher.rows.firstIndex(where: { $0.id == action.rawValue }) else {
                    preconditionFailure("Missing \(action) for \(term)")
                }
                launcher.activateRow(index)
            }

            sent.removeAll()
            select(partial)
            precondition(launcher.confirmation?.item.id == action.rawValue && sent.isEmpty)
            launcher.execute(.cancel)
            if action == .sleep {
                select("zzz")
                precondition(launcher.confirmation?.item.id == action.rawValue && sent.isEmpty)
                launcher.execute(.cancel)
            }
            select(action.englishTitle)
            waitFor { sent == [action] }
            launcher.runSystemAction(action)
            waitFor { sent == [action, action] }

            confirmations[rule] = false
            select(partial)
            precondition(!launcher.shown && launcher.confirmation == nil)
            waitFor { sent == [action, action, action] }
            confirmations[rule] = true
        }
    }

    @MainActor private static func testTrashChoice(_ launcher: Launcher) {
        let preferences = launcher.preferences
        let original = launcher.performSystem
        defer { launcher.performSystem = original }
        var sent: [SystemAction] = []
        launcher.performSystem = { sent.append($0) }
        precondition(preferences.confirmations[.emptyTrash])
        launcher.shown = true
        launcher.enter("em")
        launcher.execute(.run)
        precondition(launcher.confirmation?.item.id == "emptyTrash")
        launcher.execute(.cancel)
        launcher.enter("1+1")
        launcher.runSystemAction(.emptyTrash)
        precondition(launcher.confirmation?.item.id == "emptyTrash" && sent.isEmpty)
        launcher.execute(.cancel)
        precondition(launcher.confirmation == nil && sent.isEmpty)

        preferences.confirmations[.emptyTrash] = false
        precondition(preferences.defaults.object(forKey: "commands.confirmEmptyTrash") as? Bool == false)
        launcher.enter("em")
        launcher.activateRow(0)
        precondition(!launcher.shown && launcher.confirmation == nil)
        waitFor { sent == [.emptyTrash] }
        launcher.runSystemAction(.emptyTrash)
        waitFor { sent == [.emptyTrash, .emptyTrash] }
        precondition(!launcher.shown && launcher.confirmation == nil)
        preferences.setCommandEnabled(false, for: "emptyTrash")
        launcher.runSystemAction(.emptyTrash)
        preferences.setCommandEnabled(true, for: "emptyTrash")
        preferences.confirmations[.emptyTrash] = true
        launcher.shown = true
        launcher.enter("em")
        launcher.execute(.run)
        precondition(launcher.confirmation != nil)
        launcher.execute(.run)
        waitFor { sent.count >= 3 }
        precondition(sent == [.emptyTrash, .emptyTrash, .emptyTrash] && !launcher.shown)
    }

    @MainActor private static func testClipboardKeyword(_ preferences: Preferences) throws {
        guard let clip = preferences.keywordActions.first(where: { $0.id == "clip" }) else {
            preconditionFailure("Missing Clipboard History")
        }
        func checkSearch(_ expected: Bool) {
            precondition(Query.parse("pas").matches.contains(clip.id) == expected)
            if !expected { precondition(!Query.parse("paste").matches.contains(clip.id)) }
            for text in ["pas", "PASTE"] {
                let filter = ShortcutFilter(text: text)
                let word = preferences.keywords[clip.id]
                precondition(filter.matches(clip, shortcut: nil, keyword: word) == expected)
                precondition(filter.matches(clip, shortcut: .optionSpace, keyword: word) == expected)
            }
        }
        checkSearch(false)
        try preferences.setKeyword("paste", for: "clip")
        precondition(Query.parse("paste example").scope == "clipboard")
        precondition(Query.parse("pas").matches.first == "clip")
        checkSearch(true)
        try preferences.setKeyword("clip", for: "clip")
        checkSearch(false)
    }

    private static func testKeywordStorage() {
        let storage = MemoryDefaults()
        let key = "command.keywords"
        let old = [
            "df": ["查词", "bad.word", " LookUp ", "dict"], "in": ["out"], "out": ["IN"],
            "clip": ["剪贴板"], "emptyTrash": [], "removed": ["ghost"],
        ]
        storage.set(old, forKey: key)
        let migrated = CommandKeywords(defaults: storage)
        precondition(migrated["df"] == "lookup" && migrated["clip"] == "clip")
        precondition(migrated["in"] == "out" && migrated["out"] == "in")
        precondition(migrated["emptyTrash"] == "empty" && migrated["removed"].isEmpty)
        let delta = storage.object(forKey: key) as? [String: String]
        precondition(delta == ["df": "lookup", "in": "out", "out": "in"])
        precondition(CommandKeywords(defaults: storage) == migrated)

        // Build 10 allowed users to release a default and assign it to a different command.
        let moved = [
            "lockScreen": [], "in": ["lock"], "df": ["lookup"], "audio": ["lock2"],
            "clip": ["剪贴板"], "out": ["clip"],
        ]
        storage.set(moved, forKey: key)
        let recovered = CommandKeywords(defaults: storage)
        precondition(recovered["in"] == "lock" && recovered["lockScreen"] == "lock3")
        precondition(recovered["audio"] == "lock2" && recovered["df"] == "lookup")
        precondition(recovered["out"] == "clip" && recovered["clip"] == "clip2")
        precondition(Set(recovered.table.values).count == CommandKeywords.defaults.table.count)
        precondition(storage.object(forKey: key) is [String: String])
        precondition(CommandKeywords(defaults: storage) == recovered)

        // Recover atomically. Preserve the original data if two edits claim the same keyword.
        let conflict = ["df": ["dictionary"], "in": ["out"]]
        storage.set(conflict, forKey: key)
        precondition(CommandKeywords(defaults: storage) == .defaults)
        precondition(storage.object(forKey: key) as? [String: [String]] == conflict)
        storage.set(["df": "lookup", "in": "out"], forKey: key)
        precondition(CommandKeywords(defaults: storage) == .defaults)

        // Keep existing owners when the new process keyword is already in use.
        let taken = ["quit": "kill", "in": "kill2", "df": "lookup"]
        storage.set(taken, forKey: key)
        let numbered = CommandKeywords(defaults: storage)
        precondition(numbered["axe"] == "kill3" && numbered["quit"] == "kill")
        precondition(numbered["in"] == "kill2" && numbered["df"] == "lookup")
        precondition(CommandKeywords(defaults: storage) == numbered)

        storage.set(["axe": "axe", "quit": "kill"], forKey: key)
        precondition(CommandKeywords(defaults: storage)["axe"] == "axe")
        for id in ["axe", "quit"] {
            storage.set([id], forKey: CommandKeywords.disabledKey)
            storage.set(taken, forKey: key)
            let disabled = CommandKeywords(defaults: storage)
            precondition(disabled["axe"] == "kill" && disabled["quit"] == "kill")
            precondition(storage.object(forKey: key) as? [String: String] == taken)
        }
    }
}
