import AppKit
import SwiftUI

@main
enum NativeTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        AirL10n.select(.english)
        try testLocalization()
        try testAudio()
        try testDeviceHistory()
        try testAudioSelection()
        testConfirmationPreferences()
        try testActions()
        try testCatalog()
        try testClipboard()
        try testHotkeys()
        testRecorder()
        testSearchPreferences()
        testShortcutFilter()
        testFeedback()
        testAppearance()
        testArtwork()
        testPosition()
        try testKeywords()
        try testCommandSwitches()
        testSearchCursor()
        testLauncherMotion()
        testPreviewIdentity()
        testPreviewGeometry()
        try testCommands()
        print("Passed audio, actions, catalog, clipboard, hotkeys, appearance and launcher integration.")
    }

    @MainActor static func testCommands() throws {
        let directory = URL.temporaryDirectory.appending(path: "AirTests-\(UUID())")
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
        let preferences = Preferences(defaults: MemoryDefaults(), directory: directory, pasteboard: board)
        for action in preferences.actions {
            precondition(
                NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil) != nil, action.symbol)
        }
        let commands = Commands(preferences: preferences)
        let apps = ["Google Chrome", "Find My", "Audio MIDI Setup", "zoom.us", "Safari"].map {
            CatalogApp(
                id: $0, name: $0, aliases: [], url: URL(filePath: "/Applications/\($0).app"),
                bundleID: "test.\($0)", isRunning: $0 == "Safari")
        }
        commands.update(apps)
        for app in apps {
            let item = commands.results(for: .parse(app.name)).first
            precondition(item?.id == "app." + app.id)
            precondition(item?.badge == (app.isRunning ? "Running" : ""))
        }
        let home = commands.results(for: .parse(""))
        precondition(home.first?.id == "clip" && home.count == 7)
        precondition(home.filter { !$0.badge.isEmpty }.map(\.id) == ["app.Safari"])
        let safari = commands.results(for: .parse("Safari.app"))[0]
        commands.remember(safari)
        commands.update(apps)
        precondition(commands.results(for: .parse("")).first?.id == safari.id)
        preferences.resetLearning()
        commands.update(apps)
        precondition(commands.results(for: .parse("")).first?.id == "clip")

        testCommandRoutes(commands)

        let sampleRows =
            home
            + apps.filter { !$0.isRunning }.compactMap {
                commands.results(for: .parse($0.name)).first
            }
        let launcher = Launcher(preferences)
        launcher.index()
        defer {
            launcher.hide()
            launcher.panel.results.stop()
            preferences.history?.stop()
        }
        testPreparedHome(launcher)
        launcher.shown = true
        testResultClicks(launcher)
        testContextualFooter(launcher, rows: sampleRows, app: safari)
        testCalculations(launcher)
        testSearchEditing(launcher, board: board)
        testShortcutDestinations(launcher)
        let sample = directory.appending(path: "Example File.command")
        launcher.setRows([
            ResultItem(
                id: sample.path, title: sample.lastPathComponent, icon: .file(sample),
                action: .file(sample, reveal: true))
        ])
        precondition(launcher.rows[0].canReveal)
        launcher.execute(.complete)
        precondition(launcher.query.scope == "reveal" && launcher.query.term == sample.path)
        let offline = AudioDevice(id: "usb", name: "USB", symbol: "mic", isConnected: false, priority: 1)
        launcher.setRows([
            .note("Other row"),
            ResultItem(
                id: "offline", title: offline.name, icon: .symbol("mic"),
                action: .route(.input, offline)),
        ])
        launcher.activateRow(1)
        precondition(launcher.selected == 1 && launcher.shown)
        let disconnected = launcher.footer(launcher.rows[1])
        precondition(disconnected.warning && disconnected.hints.map(\.command) == [.pin])
        launcher.enter("12*7")
        var notices = [Feedback]()
        launcher.notify = { notices.append($0) }
        launcher.execute(.complete)
        precondition(launcher.panel.search.stringValue == "=84")
        launcher.execute(.run)
        precondition(board.string(forType: .string) == "84")
        launcher.shown = true
        launcher.enter("1/3")
        precondition(launcher.rows.first?.detail == "Copy rounded result")
        launcher.execute(.run)
        precondition(board.string(forType: .string) == "0.333333333333333")
        launcher.shown = true
        precondition(!SystemAction.sleepDisplay.isExplicit("screen off"))
        launcher.enter("em")
        precondition(launcher.rows.first?.id == "emptyTrash")
        launcher.execute(.run)
        precondition(launcher.confirmation != nil)
        launcher.selectRow(1)
        precondition(launcher.selected == 0 && launcher.confirmation != nil)
        let confirmation = launcher.footer(launcher.rows[0])
        precondition(confirmation.warning && confirmation.hints.map(\.command) == [.cancel, .run])
        launcher.execute(.cancel)
        precondition(launcher.shown && launcher.confirmation == nil)
        precondition(launcher.footer(launcher.rows[0]).isEmpty)
        try testDirectPaste(launcher, board: board)
        testClipActions(launcher, board: board)
        precondition(notices.isEmpty, "Ordinary copy operations must not show notifications.")
    }

    @MainActor private static func testCommandRoutes(_ commands: Commands) {
        for (query, id) in [
            ("light", "lightMode"), ("dark", "darkMode"), ("toggle", "toggleTheme"),
            ("appearance", "appearanceSettings"),
            ("sleep", "sleep"), ("lock", "lockScreen"), ("em", "emptyTrash"),
        ] {
            precondition(commands.results(for: .parse(query)).first?.id == id)
        }
        for query in ["appearance settings", "appearance"] {
            guard case .settings(.appearance)? = commands.results(for: .parse(query)).first?.action else {
                preconditionFailure("Expected Appearance Settings for \(query)")
            }
        }
        for (query, tab) in [
            ("permissions", SettingsTab.permissions), ("search settings", .search),
            ("confirmations", .confirmations),
        ] {
            guard case .settings(let destination)? = commands.results(for: .parse(query)).first?.action,
                destination == tab
            else { preconditionFailure("Missing settings route for \(query)") }
        }
        precondition(Query.parse("200+10%").value == "220")
        precondition(Query.parse("define 苹果").term == "苹果")
        precondition(Query.parse("kill 203").scope == "processes")
        precondition(Query.parse("axe 203").scope == "all")
        precondition(Query.parse("in desk").term == "desk")
        precondition(Query.parse("out").scope == "output")
        precondition(Commands.link("javascript:alert(1)") == nil)
        precondition(Commands.link("https://name:secret@example.org") == nil)
        precondition(Commands.link("example.org")?.scheme == "https")
        precondition(ResultItem.time("1700000000000")[1].title == "1700000000")
        precondition(ResultItem.time("inf").first?.id == "note")
    }

    @MainActor private static func testShortcutDestinations(_ launcher: Launcher) {
        var page: SettingsTab?
        launcher.openSettings = { page = $0 }
        defer {
            launcher.openSettings = nil
            launcher.shown = true
            launcher.enter("")
        }
        for (text, actionID) in [
            ("define apple", "df"), ("spell word", "sp"), ("open ", "open"),
            ("1+2", "="), ("timestamp ", "ts"), ("ip ", "ip"),
        ] {
            launcher.shown = true
            launcher.enter(text)
            launcher.settings()
            let filter = launcher.preferences.shortcutFilter
            let matching = launcher.preferences.actions.filter {
                filter.matches($0, shortcut: launcher.preferences.shortcut($0))
            }
            precondition(page == .shortcuts && matching.map(\.id) == [actionID], text)
        }
        launcher.shown = true
        launcher.settings(.shortcuts)
        precondition(launcher.preferences.shortcutFilter == ShortcutFilter())
    }

    @MainActor private static func testContextualFooter(
        _ launcher: Launcher, rows: [ResultItem], app: ResultItem
    ) {
        launcher.enter("")
        launcher.setRows(rows)
        let compact = launcher.panel.frame
        precondition(compact.height == 305 && rows.count >= 8)
        precondition(!rows[0].canReveal && app.canReveal)
        for row in rows { precondition(launcher.footer(row).isEmpty) }
        launcher.preferences.selectsOnHover = false
        launcher.selectRow(6)
        precondition(launcher.selected == 0)
        launcher.panel.results.onSelect?(7, true)
        precondition(launcher.selected == 7 && launcher.shown)
        launcher.preferences.selectsOnHover = true
        launcher.selectRow(6)
        precondition(launcher.selected == 6 && launcher.panel.frame == compact && launcher.shown)
        launcher.selectRow(rows.count)
        precondition(launcher.selected == 6)
        launcher.activateRow(0, operation: .reveal)
        precondition(launcher.selected == 6 && launcher.query.term.isEmpty && launcher.shown)
        launcher.move(1)
        precondition(launcher.first == 1 && launcher.panel.frame == compact)
        launcher.move(-7)
        precondition(launcher.first == 0 && launcher.panel.frame == compact)

        launcher.preferences.conflicts["search"] = HotkeyError.occupied
        launcher.render()
        let conflict = launcher.footer(launcher.rows[launcher.selected])
        precondition(conflict.warning && conflict.hints.map(\.command) == [.configure])
        precondition(launcher.panel.frame.height == 336 && launcher.panel.frame.maxY == compact.maxY)
        launcher.preferences.conflicts.removeAll()
        launcher.render()
        precondition(launcher.panel.frame == compact)

        launcher.enter("safari")
        launcher.setRows([app])
        let single = launcher.panel.frame
        precondition(single.height == 89 && launcher.footer(app).isEmpty)
        launcher.enter("21*2")
        precondition(launcher.footer(launcher.rows[0]).hints.map(\.command) == [.complete, .run])
        precondition(launcher.panel.frame.height == 120 && launcher.panel.frame.maxY == single.maxY)
        testResultViewport(launcher.panel, expanded: compact)
        launcher.enter("google query")
        precondition(launcher.panel.frame == single && launcher.footer(launcher.rows[0]).isEmpty)
    }

    @MainActor private static func testCalculations(_ launcher: Launcher) {
        for (start, expected) in [("1/3", "1"), ("10/3", "10")] {
            launcher.enter(start)
            launcher.execute(.complete)
            launcher.enter(launcher.panel.search.stringValue + "*3")
            precondition(launcher.rows.first?.title == expected)
            launcher.execute(.complete)
            precondition(launcher.panel.search.stringValue == "=\(expected)")
            launcher.enter(launcher.panel.search.stringValue + "-\(expected)")
            precondition(launcher.rows.first?.title == "0")
        }
        launcher.enter("sqrt(2)")
        precondition(launcher.rows.first?.detail == "Copy rounded result")
        launcher.execute(.complete)
        launcher.enter(launcher.panel.search.stringValue + "^2")
        precondition(launcher.rows.first?.title == "2" && launcher.rows.first?.detail == "Copy result")
        launcher.execute(.complete)
        launcher.enter(launcher.panel.search.stringValue + "-2")
        precondition(launcher.rows.first?.title == "0")
        launcher.enter("60 mph to km/h")
        precondition(launcher.rows.first?.title == "96.56064 km/h")
        launcher.enter("-1/2")
        launcher.execute(.complete)
        launcher.enter(launcher.panel.search.stringValue + "^2")
        precondition(launcher.rows.first?.title == "0.25")
        launcher.enter("1/(1/3*3-1)")
        precondition(launcher.query.error == "Cannot divide by zero.")
        launcher.enter("1 in to cm")
        launcher.execute(.complete)
        precondition(launcher.panel.search.stringValue == "=2.54" && launcher.query.error == nil)
        for unfinished in ["23*14+", "19.99 *", "2+(", "200/", "1/0"] {
            launcher.enter(unfinished)
            precondition(launcher.rows.count == 1 && launcher.rows[0].id == "note")
            precondition(launcher.footer(launcher.rows[0]).status == "Calculator")
        }
        launcher.enter("23*14+5")
        precondition(launcher.rows.first?.title == "327")
    }

    @MainActor private static func testPreviewIdentity() {
        var current: NSTextView?
        var pane = ReadingPane()
        pane.entryID = 1
        pane.bodyText = "first"
        pane.mounted = { current = $0 }
        let host = NSHostingView(rootView: pane)
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 220)
        host.layoutSubtreeIfNeeded()
        guard let original = current else { preconditionFailure("Missing preview") }
        precondition(original.enclosingScrollView?.verticalScroller is AirScroller)
        original.setSelectedRange(NSRange(location: 0, length: 3))
        pane.bodyText = "first, with the full contents"
        host.rootView = pane
        host.layoutSubtreeIfNeeded()
        precondition(current === original && original.selectedRange().length == 3)

        // A different copy can start with the same text. It needs an independent
        // scroll view and must not inherit the old selection or a running page scroll.
        pane.entryID = 2
        pane.bodyText = "first, with the full contents and a new line"
        host.rootView = pane
        host.layoutSubtreeIfNeeded()
        guard let next = current else { preconditionFailure("Missing second preview") }
        precondition(next !== original && next.selectedRange().length == 0)
    }

    @MainActor private static func testSelectedCopy(_ launcher: Launcher, board: NSPasteboard) {
        // Copy the selected preview text only, even if the active result contains more data.
        let preview = NSTextView()
        preview.string = "prefix selected suffix"
        preview.isEditable = false
        preview.isSelectable = true
        launcher.panel.contentView?.addSubview(preview)
        defer { preview.removeFromSuperview() }
        precondition(launcher.panel.makeFirstResponder(preview))
        preview.setSelectedRange(NSRange(location: 7, length: 8))
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: launcher.panel.windowNumber, context: nil, characters: "c",
            charactersIgnoringModifiers: "c", isARepeat: false, keyCode: 8)
        guard let event else { preconditionFailure("Missing copy event") }
        precondition(launcher.handle(event))
        precondition(launcher.shown && board.string(forType: .string) == "selected")
        _ = launcher.panel.makeFirstResponder(launcher.panel.search)
    }

    @MainActor private static func testEmptyHistory(_ preferences: Preferences) {
        guard let history = preferences.history else { preconditionFailure("Missing clipboard history.") }
        let choices: [(ClipboardEntry.Kind, String)] = [
            (.text, "text"), (.image, "an image"), (.files, "a file"),
        ]
        for mask in 0..<8 {
            for (index, choice) in choices.enumerated() {
                history.setCapture(mask & (1 << index) != 0, for: choice.0)
            }
            let row = ResultItem.clips(preferences, term: "", limit: 10).first
            if mask == 0 {
                precondition(row?.id == "types")
            } else {
                precondition(row?.id == "note")
                for (kind, description) in choices {
                    precondition(row?.detail.contains(description) == history.captures(kind))
                }
            }
        }
    }

    @MainActor private static func testClipActions(_ launcher: Launcher, board: NSPasteboard) {
        let preferences = launcher.preferences
        preferences.clipboardEnabled = true
        testEmptyHistory(preferences)
        for message in ["first", "second"] {
            board.clearContents()
            board.setString(message, forType: .string)
            launcher.enter("clip ")
            precondition(launcher.rows.first?.title == message)
        }
        testSelectedCopy(launcher, board: board)
        launcher.execute(.pin)
        precondition(launcher.rows.first?.badge == "Pinned")
        // Simulate an older list snapshot without waiting for the relative time to change.
        var rows = launcher.rows
        rows[1].detail = "TextEdit · 42 sec. ago"
        launcher.setRows(rows)
        let priorChange = board.changeCount
        launcher.selectRow(1)
        precondition(launcher.selected == 1 && board.changeCount == priorChange && launcher.shown)
        let preview = launcher.panel.search.superview?.subviews.compactMap {
            $0 as? NSHostingView<ReadingPane>
        }.first
        precondition(preview?.rootView.title == rows[1].detail)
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
        launcher.enter("clip sample-10")
        precondition(launcher.rows.first?.title == "sample-105")
        let next = launcher.rows[1].title
        launcher.execute(.delete)
        launcher.execute(.delete)
        precondition(launcher.footer(launcher.rows[0]).status == "2 deleted")
        launcher.execute(.undoDelete)
        precondition(launcher.footer(launcher.rows[0]).status == "1 deleted")
        precondition(launcher.rows.first?.title == next && preferences.history?.canUndoDelete == true)
        launcher.execute(.undoDelete)
        precondition(launcher.rows.first?.title == "sample-105" && launcher.rows.first?.badge == "Pinned")
        precondition(preferences.history?.canUndoDelete == false)
        // Exercise a second deletion before the first background refresh can run.
        launcher.hide()
        let block = String(repeating: "x", count: 1 << 20)
        for index in 0..<4 {
            board.clearContents()
            precondition(board.setString(block + "other-\(index)", forType: .string))
            preferences.history?.poll()
        }
        precondition(preferences.history?.prefersBackgroundSearch == true)
        launcher.shown = true
        launcher.enter("clip sample-10")
        waitFor { launcher.rows.first?.title == "sample-105" }
        let third = launcher.rows[2].id
        launcher.execute(.delete)
        precondition(launcher.rows.first?.title == next)
        launcher.execute(.delete)
        precondition(launcher.rows.first?.id == third && preferences.history?.deletionCount == 2)
        launcher.execute(.undoDelete)
        launcher.execute(.undoDelete)
        waitFor { launcher.rows.first?.title == "sample-105" }
        precondition(launcher.rows[1].title == next && preferences.history?.deletionCount == 0)
        launcher.execute(.delete)
        launcher.hide()
        precondition(preferences.history?.canUndoDelete == false)
    }
}
