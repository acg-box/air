import AppKit

@main
enum NativeTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        try testAudio()
        try testActions()
        try testCatalog()
        try testClipboard()
        try testHotkeys()
        try testCommands()
        print("Passed audio, actions, catalog, clipboard, hotkeys and launcher integration.")
    }

    @MainActor static func testCommands() throws {
        let directory = URL.temporaryDirectory.appending(path: "AirTests-\(UUID())")
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
        let preferences = Preferences(defaults: MemoryDefaults(), directory: directory, pasteboard: board)
        let commands = Commands(preferences: preferences)
        let apps = ["Google Chrome", "Find My", "Audio MIDI Setup", "zoom.us", "Safari"].map {
            CatalogApp(
                id: $0, name: $0, aliases: [], url: URL(filePath: "/Applications/\($0).app"),
                bundleID: "test.\($0)", isRunning: false)
        }
        commands.update(apps)
        for name in apps.map(\.name) {
            let item = commands.results(for: .parse(name)).first
            precondition(item?.id == "app." + name)
        }
        precondition(commands.results(for: .parse("")).first?.id == "clip")
        let safari = commands.results(for: .parse("Safari.app"))[0]
        commands.remember(safari)
        commands.update(apps)
        precondition(commands.results(for: .parse("")).first?.id == safari.id)
        preferences.resetLearning()
        commands.update(apps)
        precondition(commands.results(for: .parse("")).first?.id == "clip")

        for (query, id) in [
            ("light", "lightMode"), ("dark", "darkMode"), ("toggle", "toggleTheme"),
            ("sleep", "sleep"), ("lock", "lockScreen"), ("emptytrash", "emptyTrash"),
        ] {
            precondition(commands.results(for: .parse(query)).first?.id == id)
        }
        precondition(Query.parse("200+10%").value == "220")
        precondition(Query.parse("df 苹果").term == "苹果")
        precondition(Query.parse("axe 203").scope == "processes")
        precondition(Query.parse("in desk").term == "desk")
        precondition(Query.parse("out").scope == "output")
        precondition(Commands.link("javascript:alert(1)") == nil)
        precondition(Commands.link("https://name:secret@example.org") == nil)
        precondition(Commands.link("example.org")?.scheme == "https")
        precondition(ResultItem.time("1700000000000")[1].title == "1700000000")
        precondition(ResultItem.time("inf").first?.id == "note")

        let launcher = Launcher(preferences)
        launcher.index()
        defer {
            launcher.hide()
            launcher.panel.results.stop()
            preferences.history?.stop()
        }
        launcher.shown = true
        launcher.enter("1 in to cm")
        launcher.execute(.complete)
        precondition(launcher.panel.search.stringValue == "=2.54" && launcher.query.error == nil)
        let sample = directory.appending(path: "Example File.command")
        launcher.setRows([
            ResultItem(
                id: sample.path, title: sample.lastPathComponent, icon: .file(sample),
                action: .file(sample, reveal: true))
        ])
        launcher.execute(.complete)
        precondition(launcher.query.scope == "reveal" && launcher.query.term == sample.path)
        let offline = AudioDevice(id: "usb", name: "USB", symbol: "mic", isConnected: false, priority: 1)
        launcher.setRows([
            .note("Other row"),
            ResultItem(
                id: "offline", title: offline.name, icon: .symbol("mic", .systemBlue),
                action: .route(.input, offline)),
        ])
        launcher.activateRow(1)
        precondition(launcher.selected == 1 && launcher.shown)
        launcher.enter("12*7")
        launcher.execute(.complete)
        precondition(launcher.panel.search.stringValue == "=84")
        launcher.execute(.run)
        precondition(board.string(forType: .string) == "84")
        launcher.shown = true
        launcher.enter("emptytrash")
        precondition(launcher.rows.first?.id == "emptyTrash")
        launcher.execute(.run)
        precondition(launcher.confirmation != nil)
        launcher.execute(.cancel)
        precondition(launcher.shown && launcher.confirmation == nil)
        testClipActions(launcher, board: board)
    }

    @MainActor private static func testClipActions(_ launcher: Launcher, board: NSPasteboard) {
        let preferences = launcher.preferences
        preferences.clipboardEnabled = true
        for message in ["first", "second"] {
            board.clearContents()
            board.setString(message, forType: .string)
            launcher.enter("clip ")
            precondition(launcher.rows.first?.title == message)
        }
        launcher.execute(.pin)
        precondition(launcher.rows.first?.badge == "Pinned")
        launcher.move(1)
        launcher.execute(.run)
        precondition(board.string(forType: .string) == "first")
        precondition(!launcher.shown && launcher.previousApp == nil)

        // More than two pages must step through history without skipping a page.
        for index in 1...205 {
            board.clearContents()
            precondition(board.setString("sample-\(index)", forType: .string))
            preferences.history?.poll()
        }
        launcher.shown = true
        launcher.enter("clip sample-")
        precondition(launcher.rows.count == 101 && launcher.rows.last?.id == "more")
        launcher.activateRow(100)
        precondition(launcher.selected == 100 && launcher.rows.count == 201)
        precondition(launcher.rows[100].title == "sample-105")
        launcher.activateRow(200)
        precondition(launcher.selected == 200 && launcher.rows[200].title == "sample-5")
        launcher.enter("clip sample-105")
        precondition(launcher.footer(launcher.rows[0]).status == "1 match")
        launcher.execute(.pin)
        launcher.execute(.delete)
        precondition(launcher.rows.first?.id == "note" && preferences.history?.canUndoDelete == true)
        launcher.execute(.undoDelete)
        precondition(launcher.rows.first?.title == "sample-105" && launcher.rows.first?.badge == "Pinned")
        launcher.execute(.delete)
        launcher.hide()
        precondition(preferences.history?.canUndoDelete == false)
    }
}
