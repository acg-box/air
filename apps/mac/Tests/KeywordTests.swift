import AppKit

extension NativeTests {
    @MainActor static func testKeywords() throws {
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
        preferences.onUpdate = { [weak launcher] in launcher?.index() }
        launcher.index()
        let defaults = CommandKeywords.defaults
        precondition(Set(defaults.table.keys) == Set(preferences.keywordActions.map(\.id)))
        precondition(preferences.keywords == defaults && defaults.prefix(for: "search").isEmpty)
        precondition(defaults.prefix(for: "df") == "df " && defaults.prefix(for: "=") == "=")
        for (id, scope) in [
            ("df", "dictionary"), ("clip", "clipboard"), ("in", "input"), ("out", "output"),
            ("audio", "audio"), ("open", "files"), ("find", "reveal"), ("axe", "processes"),
            ("quit", "applications"), ("ts", "timestamp"), ("google", "google"), ("ip", "ip"),
            ("sp", "spelling"),
        ] {
            for word in defaults[id] {
                precondition(Query.parse(word + " air").scope == scope, word)
            }
            let key = "zz" + id
            try preferences.setKeywords([key, key.uppercased(), "新" + id], for: id)
            let prefix = preferences.keywords.prefix(for: id)
            precondition(prefix == key + " " && preferences.keywords[id].count == 2)
            precondition(Query.parse(prefix).scope == scope)
            let custom = Query.parse("新" + id + " 空气")
            precondition(custom.scope == scope && custom.term == "空气")
            for word in defaults[id] { precondition(Query.parse(word + " air").scope != scope) }
        }
        let commands = launcher.commands
        let lookup = commands.results(for: .parse("swift")).first { $0.id == "dictionary" }
        guard case .input("zzdf swift ")? = lookup?.action else {
            preconditionFailure("Old dictionary prefix")
        }
        guard case .input("zzclip ")? = commands.results(for: .parse("")).first?.action else {
            preconditionFailure("Old launcher prefix")
        }
        precondition(commands.results(for: .parse("keywords")).first?.id == "keywords")
        try preferences.setKeywords(["calc"], for: "=")
        precondition(Query.parse("calc 6*7").value == "42" && Query.parse("=6*7").value == "42")
        precondition(preferences.keywords.prefix(for: "=") == "calc ")
        try preferences.setKeywords([], for: "=")
        precondition(preferences.keywords.prefix(for: "=") == "=")

        let previous = preferences.keywords
        for words in [[], [""], ["a b"], ["zzIN"], ["x，y"], ["="], ["~"], ["'a"], ["/"], ["123"]] {
            do {
                try preferences.setKeywords(words, for: "df")
                preconditionFailure("Invalid keywords must leave settings intact")
            } catch let failure as MacActionFailure {
                if words == ["zzIN"] { precondition(failure.message.contains("Audio Input")) }
            }
            precondition(preferences.keywords == previous && Query.parse("zzdf air").scope == "dictionary")
        }
        try preferences.setKeywords(["lookup"], for: "df")
        try preferences.setKeywords(["df"], for: "in")
        let owners = preferences.keywordActions.filter {
            ShortcutFilter(text: "df").matches($0, shortcut: nil, keywords: preferences.keywords[$0.id])
        }
        precondition(owners.map(\.id) == ["in"])
        try preferences.setKeywords(["zzz"], for: "sleep")
        precondition(!SystemAction.sleep.isExplicit("sleep", keywords: preferences.keywords))
        try preferences.setKeywords(["empty.test"], for: "emptyTrash")
        precondition(commands.results(for: .parse("empty.test")).first?.id == "emptyTrash")
        try preferences.setKeywords(["em"], for: "emptyTrash")
        let restored = CommandKeywords(defaults: storage)
        precondition(restored == preferences.keywords && restored["in"] == ["df"])
        precondition(Query.parse("df studio").scope == "input")
        precondition(Query.parse("em").matches.first == "emptyTrash")
        precondition(!SystemAction.sleep.isExplicit("lock") && !SystemAction.lockScreen.isExplicit("sl"))
        precondition(SystemAction.lockScreen.isExplicit("Lock Screen") && SystemAction.sleep.isExplicit("休眠"))
        launcher.shown = true
        launcher.enter("em")
        launcher.execute(.run)
        precondition(launcher.confirmation?.item.id == "emptyTrash")
        launcher.execute(.cancel)
        try preferences.setKeywords([], for: "emptyTrash")
        precondition(CommandKeywords(defaults: storage)["emptyTrash"].isEmpty)
        launcher.enter("1+1")
        launcher.confirmEmptyTrash()
        precondition(launcher.confirmation?.item.id == "emptyTrash")
        launcher.execute(.cancel)
        precondition(launcher.confirmation == nil)
        preferences.resetKeywords()
        precondition(preferences.keywords == defaults && CommandKeywords(defaults: storage) == defaults)
        precondition(Query.parse("df air").scope == "dictionary")
    }
}
