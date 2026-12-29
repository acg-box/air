import AppKit

@MainActor
func testClipboard() throws {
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

    var history = try openHistory()
    defer { history.stop() }
    try checkHistoryPermissions(folder)
    write("before opt-in")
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
    let result = try history.restore(first.id)
    precondition(result == .copied && board.string(forType: .string) == code)
    history.poll()
    precondition(history.count == 3)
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

    try testPrivacyAndFormats(history, on: board, folder: folder)
    history.maxItems = 2
    history.retentionDays = 1
    copy("latest")
    precondition(history.count == 2 && history.search("one.txt").isEmpty)
    history.isPaused = true
    history.stop()
    history = try openHistory()
    precondition(history.isPaused && history.retentionDays == 1 && history.maxItems == 2)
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
    history.retentionDays = 0
    copy("old", at: .now.addingTimeInterval(-10 * 86_400))
    copy("current")
    precondition(history.count == 2)
    history.retentionDays = 7
    precondition(history.count == 1 && history.search("current").count == 1)
    history.stop()
    let lastChange = board.changeCount
    history.expire(at: Date.now.addingTimeInterval(8 * 86_400))
    precondition(history.count == 0 && board.changeCount == lastChange)
    history.start()
    try testBackgroundSearch(history, board: board, folder: folder)
    try testDeletionHistory(history, board: board)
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
    precondition(hits?.count == 1 && first.isTruncated && first.title.contains("row3"))
    var loaded: String?
    Task { [history] in loaded = await history.loadFullText(first.id) }
    waitFor { loaded != nil }
    precondition(loaded == block + "row3")
    precondition(history.statusMessage == nil)
    try history.clear(includingPinned: true)
    precondition(!history.prefersBackgroundSearch)
    history.stop()

    // Exercise payload eviction without allocating hundreds of megabytes.
    let store = try ClipboardStore(directory: folder.appending(path: "small"))
    let limit = ClipboardStore.Limits(cutoff: nil, maxItems: 10, maxBytes: 20)
    for value in ["a", "b", "c", "larger"] {
        let content = ClipboardContent(type: .string, data: Data(value.utf8))
        try store.save(content, app: "", bundle: "", at: .now, limits: limit)
    }
    let remaining = try store.search("", limit: 20, offset: 0)
    precondition(remaining.map(\.title) == ["larger"])
}

@MainActor private func testPrivacyAndFormats(
    _ history: ClipboardHistory, on board: NSPasteboard, folder: URL
) throws {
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
        "com.apple.is-remote-clipboard",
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

    let urls = [folder.appending(path: "one.txt"), folder.appending(path: "图片 2.png")]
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

    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)
    guard let data = bitmap?.representation(using: .png, properties: [:])
    else { throw ClipboardError.invalid }
    board.clearContents()
    precondition(board.setData(data, forType: .png))
    history.poll()
    let image = history.search("image")[0]
    precondition(image.kind == .image)
    waitFor { history.thumbnail(image.id) != nil }
    try history.restore(image.id)
    precondition(board.data(forType: .png) == data)
    try history.delete(image.id)
    precondition(history.thumbnail(image.id) == nil)

}

@MainActor private func waitFor(_ check: () -> Bool) {
    let until = Date.now.addingTimeInterval(2)
    while !check() && Date.now < until {
        RunLoop.main.run(until: .now.addingTimeInterval(0.01))
    }
    precondition(check())
}
