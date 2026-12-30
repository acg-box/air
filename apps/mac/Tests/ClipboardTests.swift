import AppKit
import ImageIO

private func testClipboardConsent() {
    precondition(
        NSPasteboard.AccessBehavior.default.permitsHistoryPolling
            && NSPasteboard.AccessBehavior.alwaysAllow.permitsHistoryPolling)
    precondition(NSPasteboard.AccessBehavior.alwaysAllow.historyGuidance == nil)
    precondition(
        NSPasteboard.AccessBehavior.default.historyGuidance
            == tr("On your first copy after setup, choose Always Allow if macOS asks.")
    )
    for access in [NSPasteboard.AccessBehavior.ask, .alwaysDeny] {
        precondition(!access.permitsHistoryPolling)
        precondition(access.historyGuidance == tr("In Paste from Other Apps, choose Always Allow for Air."))
    }
}

@MainActor
func testClipboard() throws {
    testClipboardConsent()
    testPasteCommands()
    let temporary =
        ProcessInfo.processInfo.environment["TMPDIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        } ?? .temporaryDirectory
    let folder = temporary.appending(path: "Air-\(UUID().uuidString)")
    let prefs = MemoryDefaults()
    let board = NSPasteboard.withUniqueName()
    defer {
        board.releaseGlobally()
        try? FileManager.default.removeItem(at: folder)
    }
    func write(_ value: String) {
        board.clearContents()
        precondition(board.setString(value, forType: .string))
    }
    func openHistory() throws -> ClipboardHistory {
        try ClipboardHistory(directory: folder, defaults: prefs, pasteboard: board)
    }

    try testClipboardPolicies(on: board, folder: folder.appending(path: "policies"))
    try testLegacyClipboard(on: board, folder: folder.appending(path: "legacy"))
    try testLocalizedClipboardSearch(in: folder.appending(path: "localized"))
    var history = try openHistory()
    defer { history.stop() }
    try checkHistoryPermissions(folder)
    write("before startup")
    history.poll()
    history.start()
    history.poll()
    precondition(history.count == 0)

    board.clearContents()
    history.poll()
    precondition(board.setString("late write", forType: .string))
    history.poll()
    precondition(history.search("late write").count == 1)
    try history.clear()
    board.clearContents()
    history.poll()
    history.isPaused = true
    precondition(board.setString("paused late write", forType: .string))
    history.isPaused = false
    history.poll()
    precondition(history.count == 0)

    func copy(_ value: String, at date: Date = .now) {
        write(value)
        history.poll(at: date)
    }

    let code = "  Café 100%_\n\t// 例子 ⌘\n"
    copy(code)
    let first = history.search("例子 CAFE")[0]
    precondition(first.kind == .text && first.text == code && !first.isPinned)
    precondition(history.search("%_").count == 1)
    precondition(history.search("absent").isEmpty)
    copy("another")
    copy(code)
    precondition(history.count == 2 && history.search("")[0].id == first.id)
    precondition(history.search("", limit: 1, offset: 1)[0].title == "another")
    try history.togglePin(first.id)
    copy("third")
    precondition(history.search("")[0].isPinned)
    try testRestore(first, from: history, on: board)
    try history.clear()
    precondition(history.count == 1)
    history.isPaused = true
    copy("while paused")
    write("also while paused")
    history.isPaused = false
    history.poll()
    precondition(history.count == 1)
    history.stop()
    copy("while stopped")
    history.start()
    history.poll()
    precondition(history.count == 1)

    try testPrivacyAndFormats(history, on: board)
    history.maxItems = 2
    history.setRetentionDays(1, for: .text)
    copy("latest")
    precondition(history.count == 2 && history.search("one.txt").isEmpty)
    history.isPaused = true
    history.stop()
    history = try openHistory()
    precondition(history.isPaused && history.retentionDays(for: .text) == 1 && history.maxItems == 2)
    precondition(history.excludedBundleIDs.contains("example.Excluded"))
    precondition(history.search("")[0].isPinned && history.search("latest").count == 1)
    history.isPaused = false
    history.start()
    history.poll(at: .now.addingTimeInterval(2 * 86_400))
    precondition(history.count == 1 && history.search("")[0].isPinned)
    history.maxItems = 1
    copy("no room")
    precondition(history.count == 1 && history.statusMessage != nil)
    try history.clear(includingPinned: true)
    precondition(history.count == 0)
    history.maxItems = 20
    history.setRetentionDays(0, for: .text)
    copy("old", at: .now.addingTimeInterval(-10 * 86_400))
    copy("current")
    precondition(history.count == 2)
    history.setRetentionDays(7, for: .text)
    precondition(history.count == 1 && history.search("current").count == 1)
    history.stop()
    let lastChange = board.changeCount
    history.expire(at: Date.now.addingTimeInterval(8 * 86_400))
    precondition(history.count == 0 && board.changeCount == lastChange)
    history.start()
    try testBackgroundSearch(history, board: board, folder: folder)
    try testDeletionHistory(history, board: board)
    try testOverlappingWrites(in: folder.appending(path: "concurrent"))
}

@MainActor private func testRestore(
    _ entry: ClipboardEntry, from history: ClipboardHistory, on board: NSPasteboard
) throws {
    let count = history.count
    try history.restore(entry.id)
    precondition(board.string(forType: .string) == entry.text)
    history.poll()
    precondition(history.count == count)
    let restoredChange = board.changeCount
    board.clearContents()
    precondition(board.setString("new owner", forType: .string))
    history.poll()
    precondition(board.changeCount != restoredChange && history.search("new owner").count == 1)
}

private func testPasteCommands() {
    if #available(macOS 27.3, *) { precondition(air_ax_target_key() != nil) }
    precondition(PasteMenu.matches(identifier: "paste:", role: kAXMenuItemRole))
    for id in ["pasteAsPlainText:", "delete:", "customAction", "", nil] {
        precondition(!PasteMenu.matches(identifier: id, role: kAXMenuItemRole))
    }
    for role in [kAXButtonRole, kAXMenuRole, kAXMenuBarItemRole, nil] {
        precondition(!PasteMenu.matches(identifier: "paste:", role: role))
    }
}

@MainActor private func testClipboardPolicies(on board: NSPasteboard, folder: URL) throws {
    let prefs = MemoryDefaults()
    func openHistory() throws -> ClipboardHistory {
        try ClipboardHistory(directory: folder, defaults: prefs, pasteboard: board)
    }
    let png = try clipboardPNG()
    func write(_ kind: ClipboardEntry.Kind) {
        let item = NSPasteboardItem()
        item.setString("text representation", forType: .string)
        switch kind {
        case .text: break
        case .image: item.setData(png, forType: .png)
        case .files: item.setString("file:///Users/Example/Documents/report.pdf", forType: .fileURL)
        }
        board.clearContents()
        precondition(board.writeObjects([item]))
    }

    var history = try openHistory()
    defer { history.stop() }
    let kinds = ClipboardEntry.Kind.allCases
    precondition(history.retentionDays(for: .text) == 30)
    precondition(history.retentionDays(for: .image) == 7 && history.retentionDays(for: .files) == 7)
    history.start()
    for kind in kinds {
        precondition(history.captures(kind))
        history.setCapture(false, for: kind)
        write(kind)
        history.poll()
        precondition(history.count == 0 && history.statusMessage == nil)
        // The next copy is still on the board when recording resumes.
        write(kind)
        history.setCapture(true, for: kind)
        history.poll()
        precondition(history.count == 0)
    }

    let copied = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.up))
    for kind in kinds {
        write(kind)
        history.poll(at: copied)
        history.setCapture(false, for: kind)
    }
    precondition(Set(history.search("").map(\.kind)) == Set(kinds))
    history.stop()
    history = try openHistory()
    precondition(history.retentionDays(for: .image) == 7 && history.retentionDays(for: .files) == 7)
    history.setRetentionDays(0, for: .text)
    history.setRetentionDays(2, for: .files)
    history.stop()
    history = try openHistory()
    precondition(kinds.allSatisfy { !history.captures($0) } && !history.hasEnabledTypes)
    history.start()
    write(.text)
    history.poll()
    precondition(history.count == 3)
    history.setCapture(true, for: .text)
    history.poll()
    precondition(history.hasEnabledTypes && history.count == 3)
    history.stop()
    precondition(history.retentionDays(for: .text) == 0 && history.retentionDays(for: .files) == 2)
    precondition(history.retentionDays(for: .image) == 7 && history.count == 3)
    let change = board.changeCount
    history.expire(at: copied.addingTimeInterval(2 * 86_400))
    precondition(Set(history.search("").map(\.kind)) == [.text, .image])
    history.expire(at: copied.addingTimeInterval(7 * 86_400))
    precondition(history.search("").map(\.kind) == [.text])
    history.expire(at: copied.addingTimeInterval(90 * 86_400))
    precondition(history.count == 1 && board.changeCount == change)

    for shared in [0, 90] {
        let legacy = MemoryDefaults()
        legacy.set(shared, forKey: "clipboard.days")
        let directory = folder.appending(path: "legacy-\(shared)")
        var upgraded = try ClipboardHistory(directory: directory, defaults: legacy, pasteboard: board)
        precondition(kinds.allSatisfy { upgraded.retentionDays(for: $0) == shared })
        upgraded.setRetentionDays(1, for: .image)
        upgraded = try ClipboardHistory(directory: directory, defaults: legacy, pasteboard: board)
        precondition(upgraded.retentionDays(for: .image) == 1)
        precondition(upgraded.retentionDays(for: .text) == shared)
        precondition(upgraded.retentionDays(for: .files) == shared)
    }
}

@MainActor private func testLegacyClipboard(on board: NSPasteboard, folder: URL) throws {
    let defaults = MemoryDefaults()
    defaults.set(true, forKey: "clipboard.enabled")
    let old = Date.now.addingTimeInterval(-12 * 86_400)
    let urls = [URL(filePath: "/Users/Example/Documents/report.pdf", directoryHint: .notDirectory)]
    let link = ClipboardContent(type: .fileURL, data: try JSONEncoder().encode(urls))
    let image = ClipboardContent(type: .png, data: try clipboardPNG())
    do {
        // The previous version saved no retention key if the user kept the default.
        let store = try ClipboardStore(directory: folder)
        for content in [link, image] {
            try store.save(content, app: "Example", bundle: "", at: old, limits: .init(maxItems: 5_000))
        }
    }
    var history = try ClipboardHistory(directory: folder, defaults: defaults, pasteboard: board)
    precondition(history.count == 2)
    precondition(ClipboardEntry.Kind.allCases.allSatisfy { history.retentionDays(for: $0) == 30 })
    let file = history.search("report")[0]
    let photo = history.search("image")[0]
    try history.togglePin(file.id)
    try history.togglePin(photo.id)
    history.setRetentionDays(7, for: .files)
    history.maxItems = 1
    history = try ClipboardHistory(directory: folder, defaults: defaults, pasteboard: board)
    precondition(history.count == 2 && history.retentionDays(for: .image) == 30)
    do {
        try history.togglePin(file.id)
        preconditionFailure("An unpin must not discard an item when pins exceed the count limit.")
    } catch ClipboardError.pinLimit {}
    precondition(history.count == 2 && history.search("report")[0].isPinned)
    history.maxItems = 2
    try history.togglePin(file.id)
    let unpinned = history.search("report")[0]
    precondition(unpinned.id == file.id && !unpinned.isPinned)
    history.expire(at: unpinned.date.addingTimeInterval(6 * 86_400))
    precondition(history.count == 2)
    history.expire(at: unpinned.date.addingTimeInterval(8 * 86_400))
    precondition(history.count == 1 && history.search("")[0].id == photo.id)
}

@MainActor private func testLocalizedClipboardSearch(in folder: URL) throws {
    defer { AirL10n.select(.english) }
    let store = try ClipboardStore(directory: folder)
    let urls = ["alpha.txt", "beta.txt"].map { URL(filePath: "/Users/Example/Documents/" + $0) }
    let items = [
        ClipboardContent(type: .png, data: try clipboardPNG(width: 1_536, height: 880)),
        ClipboardContent(type: .fileURL, data: try JSONEncoder().encode(urls)),
        ClipboardContent(type: .string, data: Data(" \t\n".utf8)),
        ClipboardContent(type: .string, data: Data("Whitespace".utf8)),
    ]
    for item in items {
        try store.save(item, app: "Demo", bundle: "test", at: .now, limits: .init(maxItems: 10))
    }
    let entries = try store.search("", limit: 10, offset: 0)
    guard let image = entries.first(where: { $0.kind == .image }),
        let files = entries.first(where: { $0.kind == .files }),
        let blank = entries.first(where: { $0.text == " \t\n" })
    else { preconditionFailure("Missing clipboard search fixtures") }

    // The same rows must remain searchable after each language change.
    for language in InterfaceLanguage.allCases where language != .system {
        AirL10n.select(language)
        for (query, expected) in [
            (image.title, image.id), (tr("Images"), image.id), ("Image 1536", image.id),
            (files.title, files.id), (tr("Files"), files.id), (tr("File links"), files.id),
            (blank.title, blank.id),
        ] {
            let hits = try store.search(query, limit: 10, offset: 0)
            precondition(hits.contains { $0.id == expected }, "\(language) · \(query)")
        }
    }
    AirL10n.select(.simplifiedChinese)
    for (query, expected) in [
        ("图像", image.id), ("图像 1536", image.id), ("Image", image.id),
        ("文件链接 alpha", files.id), ("空白字符", blank.id),
    ] {
        let hits = try store.search(query, limit: 10, offset: 0)
        precondition(hits.map(\.id) == [expected], query)
    }
    let missing = try store.search("图像 9999", limit: 10, offset: 0)
    precondition(missing.isEmpty)
    let literal = ClipboardContent(type: .string, data: Data("图像 1536".utf8))
    try store.save(literal, app: "Demo", bundle: "test", at: .now, limits: .init(maxItems: 10))
    let mixed = try store.search("图像 1536", limit: 10, offset: 0)
    precondition(mixed.map(\.kind) == [.text, .image])
}

private func checkHistoryPermissions(_ folder: URL) throws {
    let fm = FileManager.default
    let folderAttributes = try fm.attributesOfItem(atPath: folder.path)
    let dbPath = folder.appending(path: "History.sqlite").path
    let dbAttributes = try fm.attributesOfItem(atPath: dbPath)
    precondition(folderAttributes[.posixPermissions] as? Int == 0o700)
    precondition(dbAttributes[.posixPermissions] as? Int == 0o600)
    let flags = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
    precondition(flags.isExcludedFromBackup == true)
}

@MainActor private func testDeletionHistory(_ history: ClipboardHistory, board: NSPasteboard) throws {
    history.start()
    history.maxItems = 50
    for index in 1...22 {
        board.clearContents()
        precondition(board.setString("copy-\(index)", forType: .string))
        history.poll()
    }
    let saved = history.search("copy-")
    precondition(saved.count == 22)
    for item in saved { try history.delete(item.id) }
    precondition(history.count == 0)
    for _ in 0..<20 { try history.undoDelete() }
    precondition(history.count == 20 && !history.canUndoDelete)
    precondition(history.search("copy-22").isEmpty && history.search("copy-21").isEmpty)
    let current = history.search("copy-20")
    guard let item = current.first else { preconditionFailure("The last undo failed") }
    try history.delete(item.id)
    try history.clear(includingPinned: true)
    try history.undoDelete()
    precondition(history.count == 0 && !history.canUndoDelete)
}

@MainActor private func testBackgroundSearch(_ history: ClipboardHistory, board: NSPasteboard, folder: URL)
    throws
{
    func copy(_ text: String) {
        board.clearContents()
        precondition(board.setString(text, forType: .string))
        history.poll()
    }
    // A search runs on a read-only handle while the UI can still accept new input.
    let block = String(repeating: "x", count: 1 << 20)
    for n in 0..<4 { copy(block + "row\(n)") }
    precondition(history.prefersBackgroundSearch)
    var hits: [ClipboardEntry]?
    let abandoned = Task { [history] in await history.searchAsync("row") }
    abandoned.cancel()
    Task { [history] in
        let cancelled = await abandoned.value
        precondition(cancelled.isEmpty)
        hits = await history.searchAsync("row3")
    }
    waitFor { hits != nil }
    guard let first = hits?.first else { preconditionFailure("No history match") }
    precondition(hits?.count == 1 && first.isTruncated && first.title.prefix(16).contains("row3"))
    var loaded: String?
    Task { [history] in loaded = await history.loadFullText(first.id) }
    waitFor { loaded != nil }
    precondition(loaded == block + "row3")
    try testInterruptedSearch(history, expected: first.id)
    precondition(history.statusMessage == nil)
    try history.clear(includingPinned: true)
    precondition(!history.prefersBackgroundSearch)
    history.stop()

    // Exercise payload eviction without allocating hundreds of megabytes.
    let store = try ClipboardStore(directory: folder.appending(path: "small"))
    let limit = ClipboardStore.Limits(maxItems: 10, maxBytes: 20)
    for value in ["a", "b", "c", "larger"] {
        let content = ClipboardContent(type: .string, data: Data(value.utf8))
        try store.save(content, app: "", bundle: "", at: .now, limits: limit)
    }
    let remaining = try store.search("", limit: 20, offset: 0)
    precondition(remaining.map(\.title) == ["larger"])
    let text = "Example 1 " + String(repeating: "0", count: 2_048) + " Example 100 CAFÉ 纸飞机"
    try store.save(
        .init(type: .string, data: Data(text.utf8)), app: "Demo", bundle: "test", at: .now,
        limits: .init(maxItems: 10))
    for term in ["Example 100", "纸飞机", "cafe"] {
        let rows = try store.search(term, limit: 3, offset: 0)
        let expected = term == "cafe" ? "CAFÉ" : term
        precondition(rows.count == 1 && rows[0].title.prefix(24).contains(expected))
    }
    var checkedPreview = false
    Task {
        let phrase = await ReadingPane.firstHit(in: text, query: "example 100")
        let accent = await ReadingPane.firstHit(in: text, query: "cafe")
        let fallback = await ReadingPane.firstHit(in: text, query: "Demo 纸飞机")
        let sourceOnly = await ReadingPane.firstHit(in: text, query: "Demo")
        precondition(phrase == (text as NSString).range(of: "Example 100"))
        precondition(accent == (text as NSString).range(of: "CAFÉ"))
        precondition(fallback == (text as NSString).range(of: "纸飞机") && sourceOnly == nil)
        checkedPreview = true
    }
    waitFor { checkedPreview }
    let bySource = try store.search("Demo", limit: 1, offset: 0)
    precondition(bySource.first?.title.hasPrefix("Example 1 ") == true)
}

private func waitForInterruption(_ interrupted: () -> Bool) {
    let deadline = ContinuousClock.now + .seconds(5)
    while !interrupted() && ContinuousClock.now < deadline {
        Thread.sleep(forTimeInterval: 0.001)
    }
    precondition(interrupted())
}

@MainActor private func testInterruptedSearch(_ history: ClipboardHistory, expected: Int64) throws {
    let inProgress = DispatchGroup()
    inProgress.enter()
    var result: [ClipboardEntry]?
    Task {
        do {
            var first = true
            result = try await history.readLatest { reader in
                if first {
                    first = false
                    try await reader.duringRead { interrupted in
                        inProgress.leave()
                        waitForInterruption(interrupted)
                    }
                }
                return try await reader.search("row3", limit: 1, offset: 0)
            }
        } catch {
            preconditionFailure("The current query must resume if the write fails.")
        }
    }
    waitFor { inProgress.wait(timeout: .now()) == .success }
    do {
        try history.delete(-1)
        preconditionFailure("The missing item must cause the write to fail.")
    } catch ClipboardError.missing {}
    waitFor { result != nil }
    precondition(result?.first?.id == expected)
}

@MainActor private func testOverlappingWrites(in folder: URL) throws {
    let store = try ClipboardStore(directory: folder)
    let reader = store.reader
    let limits = ClipboardStore.Limits(maxItems: 20)
    let marker = "unique marker for the overlapping clipboard search"
    let content = ClipboardContent(type: .string, data: Data(marker.utf8))
    try store.save(content, app: "Test", bundle: "", at: .now, limits: limits)

    func duringSearch(_ write: () throws -> Void) throws {
        let started = DispatchSemaphore(value: 0)
        let cancelled = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                try await reader.duringRead { interrupted in
                    started.signal()
                    waitForInterruption(interrupted)
                }
                preconditionFailure("The writer must interrupt the scan.")
            } catch is CancellationError {
                cancelled.signal()
            } catch {
                preconditionFailure("A cancelled scan must not cause a storage error.")
            }
        }
        precondition(started.wait(timeout: .now() + 5) == .success)
        try write()
        precondition(cancelled.wait(timeout: .now() + 5) == .success)
    }

    try duringSearch {
        let fresh = ClipboardContent(type: .string, data: Data("new copy".utf8))
        try store.save(fresh, app: "Test", bundle: "", at: .now, limits: limits)
    }
    let matches = try store.search("new copy", limit: 2, offset: 0)
    guard matches.count == 1, let item = matches.first else { preconditionFailure("Lost copy") }
    try duringSearch { try store.togglePin(item.id, limits: limits) }
    try duringSearch {
        let removed = try store.delete(item.id)
        precondition(removed.pinned && removed.content.text == "new copy")
    }
    try duringSearch { try store.trim(to: limits) }
    try duringSearch { try store.clear(includingPinned: true) }
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    let data = try Data(contentsOf: folder.appending(path: "History.sqlite"))
    let totals = try store.statistics()
    precondition(totals.count == 0 && !files.contains { $0.hasSuffix("-wal") || $0.hasSuffix("-journal") })
    precondition(data.range(of: content.data) == nil)
}

@MainActor private func testPrivacyAndFormats(_ history: ClipboardHistory, on board: NSPasteboard) throws {
    func copy(_ text: String) {
        board.clearContents()
        precondition(board.setString(text, forType: .string))
        history.poll()
    }

    // Privacy markers can be on the second item of a copy.
    history.excludedBundleIDs = ["example.Excluded"]
    for marker in [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword",
        "com.apple.is-remote-clipboard", "com.apple.pasteboard.promised-file-url",
        "com.apple.pasteboard.promised-file-content-type", "com.apple.NSFilePromiseItemMetaData",
        "com.apple.fileprovider.item",
    ] {
        let visible = NSPasteboardItem()
        let hidden = NSPasteboardItem()
        visible.setString("should be ignored", forType: .string)
        hidden.setData(Data(), forType: .init(marker))
        board.clearContents()
        precondition(board.writeObjects([visible, hidden]))
        history.poll()
        precondition(history.count == 1)
    }
    for app in [
        "com.apple.Passwords", "com.1password.1password", "example.excluded",
        "example.excluded.helper",
    ] {
        let item = NSPasteboardItem()
        item.setString("ignored", forType: .string)
        item.setString(app, forType: .init("org.nspasteboard.source"))
        board.clearContents()
        precondition(board.writeObjects([item]))
        history.poll()
        precondition(history.count == 1)
    }
    let exclusions = history.excludedBundleIDs
    precondition(!ClipboardContent.excluded("example.ExcludedSibling", by: exclusions))
    copy(String(repeating: "x", count: (2 << 20) + 1))
    precondition(history.count == 1 && history.statusMessage != nil)

    let long = String(repeating: "abc", count: 5_000) + "\nneedle"
    copy(long)
    let item = history.search("needle")[0]
    precondition(item.text?.count == 2_048 && item.isTruncated && item.title.contains("needle"))
    let text = try history.fullText(item.id)
    precondition(text == long)
    try history.restore(item.id)
    precondition(board.string(forType: .string) == long)
    try history.delete(item.id)
    do {
        try history.restore(item.id)
        preconditionFailure("A removed item must not be available")
    } catch ClipboardError.missing {}

    // Synthetic URLs need no backing files, even for restore. Reject a whole list
    // if any item is unsafe, including its alternate text and image representations.
    let documents = URL(filePath: "/Users/Example/Documents", directoryHint: .isDirectory)
    let urls = ["one.txt", "图片 2.png", "Slides.key"].map {
        documents.appending(path: $0, directoryHint: .notDirectory)
    }
    let generic = NSPasteboardItem()
    generic.setString(urls[0].absoluteString, forType: .URL)
    generic.setString("alternate label", forType: .string)
    board.clearContents()
    precondition(board.writeObjects([generic]))
    history.poll()
    precondition(history.count == 1)
    for value in [
        "https://example.org/report.txt", "file://server/share/one", "file:////server/share/one",
        "file:relative", "file:///tmp/archive.zip", "file:///private/var/folders/xx/yy/T/photo.png",
        "file:///Users/Example/.ssh/config", "file:///Users/Example/%2Eenv.local",
        "file:///Users/Example/id_ed25519", "file:///Users/Example/private.key",
        "file:///Users/Example/token.PEM", "file:///Users/Example/Credentials.json",
        "file:///Users/Example/Secrets/cache.txt", "file:///Users/Example/one%2ftwo",
        "file:///Users/Example/report.txt?token=example", "file:///Users/Example/.hidden/one.txt",
    ] {
        let good = NSPasteboardItem()
        good.setString(urls[0].absoluteString, forType: .fileURL)
        good.setString("fallback", forType: .string)
        let other = NSPasteboardItem()
        other.setString(value, forType: .fileURL)
        board.clearContents()
        precondition(board.writeObjects([good, other]))
        history.poll()
        precondition(history.count == 1, value)
    }
    board.clearContents()
    precondition(board.writeObjects(urls as [NSURL]))
    history.poll()
    let files = history.search("one 图片")[0]
    precondition(files.kind == .files && files.text == nil)
    try history.restore(files.id)
    let restored = board.readObjects(
        forClasses: [NSURL.self],
        options: [.urlReadingFileURLsOnly: true])
    precondition(restored as? [URL] == urls)

    try testImagePreview(history, on: board)
    try testRotatedPreview()
}

@MainActor private func testRotatedPreview() throws {
    let png = try clipboardPNG(width: 600, height: 100)
    let data = NSMutableData()
    guard let source = CGImageSourceCreateWithData(png as CFData, nil),
        let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)
    else { throw ClipboardError.invalid }
    let properties = [kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue]
    CGImageDestinationAddImageFromSource(destination, source, 0, properties as CFDictionary)
    precondition(CGImageDestinationFinalize(destination))
    let content = ClipboardContent(type: .init("public.jpeg"), data: data as Data)
    let title = try content.metadata().title
    let preview = content.thumbnail(maxPixelSize: 600)
    precondition(title == "Image · 100 × 600" && preview?.width == 100 && preview?.height == 600)
}

@MainActor private func testImagePreview(_ history: ClipboardHistory, on board: NSPasteboard) throws {
    let data = try clipboardPNG(width: 1_536, height: 768)
    board.clearContents()
    precondition(board.setData(data, forType: .png))
    history.poll()
    let image = history.search("image")[0]
    precondition(image.kind == .image)
    let abandoned = Task { await history.loadImagePreview(image.id) == nil }
    abandoned.cancel()
    var preview: NSImage?
    Task {
        let cancelled = await abandoned.value
        precondition(cancelled)
        preview = await history.loadImagePreview(image.id)
    }
    waitFor { history.thumbnail(image.id) != nil && preview != nil }
    guard let preview, let thumbnail = history.thumbnail(image.id),
        let pixels = preview.representations.first as? NSBitmapImageRep
    else { preconditionFailure("Missing clipboard image") }
    precondition(pixels.pixelsWide == 768 && pixels.pixelsHigh == 384)
    // Each stripe is four pixels wide here, but narrower than one pixel in the list icon.
    let dark = pixels.colorAt(x: 321, y: 192)?.usingColorSpace(.sRGB)
    let light = pixels.colorAt(x: 325, y: 192)?.usingColorSpace(.sRGB)
    precondition((dark?.redComponent ?? 1) < 0.2 && (light?.redComponent ?? 0) > 0.8)
    let icon = thumbnail.representations.first
    precondition(icon?.pixelsWide == 128 && icon?.pixelsHigh == 64)
    testImagePreviewSwitch(id: image.id, thumbnail: thumbnail, preview: preview)
    try history.restore(image.id)
    precondition(board.data(forType: .png) == data)
    try history.delete(image.id)
    precondition(history.thumbnail(image.id) == nil)
    var checkedDeletion = false
    Task {
        let removed = await history.loadImagePreview(image.id)
        precondition(removed == nil)
        checkedDeletion = true
    }
    waitFor { checkedDeletion }
}

@MainActor private func testImagePreviewSwitch(id: Int64, thumbnail: NSImage, preview: NSImage) {
    var pane = ReadingPane()
    pane.entryID = id
    pane.loadImage = { _ in nil }
    let success: ReadingPane.Loaded = (id, nil, preview)
    let failure: ReadingPane.Loaded = (id, nil, nil)
    guard case .loadingImage = pane.preview(after: nil),
        case .imageUnavailable = pane.preview(after: failure)
    else { preconditionFailure("A pending image must be distinct from a failed preview") }

    pane.thumbnail = thumbnail
    guard case .image(let initial) = pane.preview(after: nil), initial === thumbnail,
        case .image(let sharp) = pane.preview(after: success), sharp === preview,
        case .image(let fallback) = pane.preview(after: failure), fallback === thumbnail
    else { preconditionFailure("Keep the thumbnail until a sharper image is available") }

    // The old request can finish after SwiftUI receives the next selected item.
    pane.entryID = id + 1
    pane.thumbnail = nil
    guard case .loadingImage = pane.preview(after: success),
        case .loadingImage = pane.preview(after: failure)
    else { preconditionFailure("An old image result must not replace the next preview") }
}

@MainActor private func clipboardPNG(width: Int = 2, height: Int = 2) throws -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)
    guard let bitmap, let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext
    else { throw ClipboardError.invalid }
    for x in stride(from: 0, to: width, by: 8) {
        context.setFillColor(gray: x.isMultiple(of: 16) ? 0 : 1, alpha: 1)
        context.fill(CGRect(x: x, y: 0, width: 8, height: height))
    }
    guard let data = bitmap.representation(using: .png, properties: [:])
    else { throw ClipboardError.invalid }
    return data
}

@MainActor func waitFor(_ check: () -> Bool) {
    let until = Date.now.addingTimeInterval(2)
    while !check() && Date.now < until {
        RunLoop.main.run(until: .now.addingTimeInterval(0.01))
    }
    precondition(check())
}
