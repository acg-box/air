import AppKit

@MainActor
func testCatalog() throws {
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appending(path: "Air-Catalog-\(UUID())")
    try manager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: root) }
    let applications = root.appending(path: "Applications")

    // Construct bundle metadata only. No executable code, external launches, or user settings.
    func app(_ path: String, id: String, background: Bool = false) throws -> URL {
        let url = root.appending(path: path + ".app")
        let executable = url.appending(path: "Contents/MacOS/Sample")
        try manager.createDirectory(
            at: executable.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try Data().write(to: executable)
        let metadata: [String: Any] = [
            "CFBundleExecutable": "Sample",
            "CFBundleIdentifier": id,
            "CFBundlePackageType": "APPL",
            "CFBundleDisplayName": "微信",
            "LSUIElement": !background,
            "LSBackgroundOnly": background,
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: metadata,
            format: .xml, options: 0)
        try data.write(to: url.appending(path: "Contents/Info.plist"))
        return url
    }

    let original = try app("Applications/WeChat", id: "test.wechat")
    _ = try app("Applications/WeChat.app/Contents/Helper", id: "test.helper")
    _ = try app("Applications/Background", id: "test.agent", background: true)
    let nested = try app("Applications/Older/WeChat", id: "test.wechat")
    let linked = try app("Elsewhere/Linked", id: "test.link")
    let nix = applications.appending(path: "Nix Apps")
    try manager.createDirectory(at: nix, withIntermediateDirectories: true)
    try manager.createSymbolicLink(at: nix.appending(path: "Linked.app"), withDestinationURL: linked)
    let target = try app("Elsewhere/Aliased", id: "test.alias")
    let bookmark = try target.bookmarkData(options: .suitableForBookmarkFile)
    try URL.writeBookmarkData(bookmark, to: applications.appending(path: "App Alias"))
    let running = try app("Outside/Other", id: "test.outside")
    let apps = AppInventory.scan(
        roots: [applications], foreground: [running], runningIDs: ["test.link"])
    precondition(Set(apps.map(\.id)) == ["test.wechat", "test.link", "test.outside", "test.alias"])
    guard let chat = apps.first(where: { $0.id == "test.wechat" }) else { preconditionFailure() }
    precondition(chat.url.standardizedFileURL.path == original.path && !chat.isRunning)
    precondition(chat.name == "微信" && chat.aliases.contains("WeChat"))
    precondition(Set(chat.pinyin) == ["weixin", "wx"])
    precondition(apps.filter(\.isRunning).count == 2)
    let alias = apps.first { $0.id == "test.alias" }
    precondition(alias?.aliases.contains("App Alias") == true)
    let alternate = AppInventory.scan(roots: [applications], foreground: [nested])
    let chosen = alternate.first { $0.id == "test.wechat" }
    precondition(chosen?.url.standardizedFileURL.path == nested.path)

    // Check built-in application locations independently of the Spotlight index and system language.
    let system = AppInventory.scan(roots: [
        URL(filePath: "/System/Applications"),
        URL(filePath: "/System/Library/CoreServices/Finder.app"),
    ])
    let ids = Set(system.map(\.id))
    let required = ["com.apple.finder", "com.apple.Terminal", "com.apple.calculator"]
    precondition(ids.isSuperset(of: required))

    let files = root.appending(path: "Documents")
    try manager.createDirectory(at: files, withIntermediateDirectories: true)
    for name in ["Report 1.txt", "Report 10.txt", "Report 2.txt", ".hidden"] {
        try Data().write(to: files.appending(path: name))
    }
    let prefix = files.path + "/rep"
    let reports = try FileMatches.directory(prefix, limit: 2)
    precondition(reports.map(\.lastPathComponent) == ["Report 1.txt", "Report 2.txt"])
    let exact = files.appending(path: "Report 10.txt")
    let direct = try FileMatches.directory(exact.absoluteString, limit: 1)
    let named = try FileMatches.directory(exact.path, limit: 10)
    let contents = try FileMatches.directory(files.path + "/", limit: 10)
    let remote = try FileMatches.directory("file://remote.invalid/share", limit: 10)
    let home = try FileMatches.directory("~", limit: 1)
    precondition(direct.first?.path == exact.path && named.count == 1)
    precondition(contents.count == 4 && remote.isEmpty && home == [.homeDirectory])

    let candidates = [
        "enclosed-report.pdf", "Report 2.txt", "Report", ".private/report",
        "Library/report", "Test.app/Contents/report",
    ].map { URL.homeDirectory.path + "/" + $0 }
    let matches = FileMatches.indexed(candidates, for: "report", limit: 10)
    precondition(matches.map(\.lastPathComponent) == ["Report", "Report 2.txt", "enclosed-report.pdf"])

    let hidden = Array(repeating: URL.homeDirectory.path + "/Library/report", count: 100)
    let visible = FileMatches.indexed(hidden + [candidates[2]], for: "report", limit: 1)
    precondition(visible.first?.lastPathComponent == "Report")

    // NSMetadataQuery does not supply an arbitrary attribute through its sort-key API.
    // Read the path from the item even if the file has never entered Spotlight's index.
    let query = CatalogTestQuery()
    guard let item = CatalogTestItem(url: exact) else { preconditionFailure() }
    query.items = [item]
    let hits = FileMatches.gather(query, for: "report", limit: 10)
    precondition(hits.map(\.lastPathComponent) == ["Report.txt"])

    let search = FileSearch(makeQuery: { CatalogTestQuery() })
    var results: FileSearch.Response?
    search.search("  ") { results = $0 }
    precondition(results == .success([]))
    results = nil
    search.search(files.path + "/absent") { results = $0 }
    waitFor { results != nil }
    precondition(results == .success([]))
    search.search(exact.path + "/child") { results = $0 }
    waitFor { results == .failure(.folder) }
    search.search("report") { results = $0 }
    waitFor { results == .failure(.spotlight) }
    search.search(prefix) { _ in preconditionFailure("A canceled request published results.") }
    search.cancel()
}

private final class CatalogTestQuery: NSMetadataQuery {
    var items = [NSMetadataItem]()
    override func start() -> Bool { false }
    override var resultCount: Int { items.count }
    override func result(at index: Int) -> Any { items[index] }
}

private final class CatalogTestItem: NSMetadataItem {
    override func value(forAttribute key: String) -> Any? {
        guard key == NSMetadataItemPathKey else { return nil }
        return URL.homeDirectory.appending(path: "Documents/Report.txt").path
    }
}
