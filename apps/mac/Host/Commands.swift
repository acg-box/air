import AppKit

enum Destination {
    case launch(CatalogApp)
    case system(SystemAction)
    case input(String)
    case settings(SettingsTab)
    case route(AudioDirection, AudioDevice)
    case process(ProcessEntry)
    case dictionary(String)
    case file(URL, reveal: Bool)
    case copy(String)
    case clip(ClipboardEntry)
    case enableHistory
    case resumeHistory
    case moreHistory
    case website(URL)
    case none
}

enum Artwork {
    case file(URL)
    case symbol(String)
    case picture(NSImage)
}

struct ResultItem: Identifiable {
    let id: String
    let title: String
    var detail = ""
    var badge = ""
    var key = ""
    let icon: Artwork
    let action: Destination
    var preview: String?

    var canReveal: Bool {
        switch action {
        case .launch, .file: true
        default: false
        }
    }

    static func note(_ title: String, _ detail: String = "", symbol: String = "magnifyingglass") -> ResultItem
    {
        ResultItem(id: "note", title: title, detail: detail, icon: .symbol(symbol), action: .none)
    }
}

struct Query: Decodable {
    let scope: String
    let term: String
    let matches: [String]
    let value: String?
    let rounded: Bool
    let continuation: String?
    let error: String?

    static func parse(_ text: String) -> Query {
        if !text.utf8.contains(0), let result = air_search(text) {
            defer { air_free(result) }
            let data = Data(bytes: result, count: strlen(result))
            if let query = try? JSONDecoder().decode(Self.self, from: data) { return query }
        }
        return Query(
            scope: "all", term: "", matches: [], value: nil, rounded: false, continuation: nil,
            error: "Can’t read this query.")
    }
}

@MainActor
final class Commands {
    private struct Usage: Codable {
        var uses: UInt32 = 0
        var recent: UInt64 = 0
    }

    private struct Candidate: Encodable {
        let id: String
        let name: String
        let aliases: [String]
        let app: Bool
        let priority: Int
        let uses: UInt32
        let recent: UInt64
    }

    private struct Catalog: Encodable {
        let items: [Candidate]
        let keywords: [String: [String]]
    }

    private var items = [String: ResultItem]()
    private var usage = [String: Usage]()
    private let preferences: Preferences

    init(preferences: Preferences) { self.preferences = preferences }

    @discardableResult func remember(_ item: ResultItem) -> Bool {
        // Only learn launches and benign commands. A recent destructive
        // command must not become the default action in an empty field.
        guard items[item.id] != nil else { return false }
        switch item.action {
        case .launch, .input, .system(.lightMode), .system(.darkMode), .system(.toggleTheme): break
        default: return false
        }
        var record = usage[item.id, default: Usage()]
        record.uses = min(record.uses, 999_999) + 1
        record.recent = UInt64(Date.now.timeIntervalSince1970 * 1_000)
        usage[item.id] = record
        if let data = try? JSONEncoder().encode(usage) {
            preferences.defaults.set(data, forKey: "learning")
        }
        return true
    }

    func update(_ apps: [CatalogApp]) {
        let saved = preferences.defaults.data(forKey: "learning") ?? Data()
        usage = (try? JSONDecoder().decode([String: Usage].self, from: saved)) ?? [:]
        var candidates = [Candidate]()
        items.removeAll(keepingCapacity: true)

        func add(_ item: ResultItem, _ aliases: [String], _ priority: Int = 0) {
            guard items[item.id] == nil else { return }
            items[item.id] = item
            let record = usage[item.id, default: Usage()]
            candidates.append(
                Candidate(
                    id: item.id, name: item.title, aliases: aliases,
                    app: item.id.hasPrefix("app."), priority: priority, uses: record.uses,
                    recent: record.recent))
        }

        let favorites = [
            "com.apple.finder": 16, "com.apple.Safari": 14,
            "com.apple.systempreferences": 12, "com.apple.Terminal": 10,
        ]
        for app in apps where app.bundleID != Bundle.main.bundleIdentifier || app.bundleID == nil {
            add(
                ResultItem(
                    id: "app." + app.id, title: app.name, badge: app.isRunning ? "Running" : "",
                    icon: .file(app.url), action: .launch(app)), app.aliases,
                favorites[app.bundleID ?? ""] ?? 0)
        }
        func command(
            _ id: String, _ title: String, _ symbol: String, _ aliases: [String],
            _ priority: Int = 0, action: Destination? = nil
        ) {
            let words = preferences.keywords[id]
            add(
                ResultItem(
                    id: id, title: title, badge: preferences.label(id),
                    icon: .symbol(symbol), action: action ?? .input(preferences.keywords.prefix(for: id))),
                words + aliases, priority)
        }
        let priority = ["clip": 20, "in": 18, "toggleTheme": 17, "out": 15]
        for tool in preferences.keywordActions {
            command(
                tool.id, tool.launcherTitle, tool.symbol, tool.synonyms, priority[tool.id] ?? 0,
                action: SystemAction(rawValue: tool.id).map(Destination.system))
        }
        command(
            "settings", "Air Settings", "gearshape",
            ["settings", "preferences", "设置"], action: .settings(.general))
        command(
            "appearanceSettings", "Appearance Settings", "paintpalette",
            ["glass", "liquid glass", "tint", "外观设置", "玻璃", "液态玻璃", "色调"], action: .settings(.appearance))
        command(
            "shortcuts", "Global Shortcuts", "keyboard",
            ["shortcuts", "hotkeys", "keys", "快捷键"], action: .settings(.shortcuts))
        command(
            "keywords", "Command Keywords", "textformat.abc",
            ["keywords", "prefixes", "aliases", "前缀", "关键词", "关键字"], action: .settings(.keywords))
        let catalog = Catalog(items: candidates, keywords: preferences.keywords.table)
        guard let data = try? JSONEncoder().encode(catalog), air_index(String(decoding: data, as: UTF8.self))
        else {
            preferences.settingsMessage =
                "Air couldn’t update search. Check for duplicate keywords in Settings."
            return
        }
    }

    private static let approximation: NSImage = {
        let image = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
            let mark = NSAttributedString(string: "≈", attributes: [.font: NSFont.systemFont(ofSize: 20)])
            let size = mark.size()
            mark.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            return true
        }
        image.isTemplate = true
        return image
    }()

    func results(for query: Query) -> [ResultItem] {
        if let result = query.value {
            return [
                ResultItem(
                    id: "answer", title: result,
                    detail: query.rounded ? "Copy rounded result" : "Copy result",
                    icon: query.rounded ? .picture(Self.approximation) : .symbol("equal"),
                    action: .copy(result))
            ]
        }
        if let error = query.error, query.matches.isEmpty {
            return [.note(error, "Edit the expression to try again.", symbol: "plus.forwardslash.minus")]
        }
        if query.scope == "calculator" && !["=", "＝"].contains(query.term) {
            return [
                .note(
                    "Complete the expression", "Type the next number or close the parentheses.",
                    symbol: "plus.forwardslash.minus")
            ]
        }
        if query.term.hasPrefix("=") || query.term.hasPrefix("＝") {
            return [
                .note(
                    "Enter an expression", "Try 19.99 × 3, 15% of 80 or 255 to hex",
                    symbol: "plus.forwardslash.minus")
            ]
        }
        var results = query.matches.compactMap { items[$0] }
        let assigned =
            results.first.map { first in
                preferences.keywords[first.id].contains { $0.lowercased() == query.term.lowercased() }
            } ?? false
        if !assigned, let url = Self.link(query.term),
            results.first?.id.hasPrefix("app.") != true || query.term.contains("://")
        {
            results.insert(
                ResultItem(
                    id: "url", title: query.term, detail: "Open in your default browser",
                    icon: .symbol("globe"), action: .website(url)), at: 0)
        }
        if !query.term.isEmpty, query.term.count < 2_048 {
            if DictionaryLookup.url(for: query.term) != nil {
                results.append(
                    ResultItem(
                        id: "dictionary", title: "Define “\(query.term)”", badge: "Dictionary",
                        icon: .symbol("book"),
                        action: .input(preferences.keywords.prefix(for: "df") + query.term + " ")))
            }
            results += Self.web(query.term)
        }
        return results
    }

    static func link(_ raw: String) -> URL? {
        guard !raw.contains(where: \.isWhitespace) else { return nil }
        let address = raw.contains("://") ? raw : "https://" + raw
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(),
            ["http", "https"].contains(scheme), let host = url.host,
            !host.isEmpty, url.user == nil, url.password == nil
        else { return nil }
        if !raw.contains("://"), host != "localhost" {
            guard host.contains("."), let suffix = host.split(separator: ".").last,
                suffix.count >= 2, suffix.allSatisfy(\.isLetter)
            else { return nil }
        }
        return url
    }

    static func web(_ term: String) -> [ResultItem] {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.google.com"
        components.path = "/search"
        components.queryItems = [URLQueryItem(name: "q", value: term)]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(
            of: "+", with: "%2B")
        guard !term.isEmpty, let url = components.url else { return [] }
        return [
            ResultItem(
                id: "web", title: "Search Google for “\(term)”", badge: "Web Search",
                icon: .symbol("globe"), action: .website(url))
        ]
    }
}

extension SystemAction {
    // A partial search or a newly assigned shorthand must not interrupt the session on one Return.
    func isExplicit(_ term: String, keywords: CommandKeywords = .defaults) -> Bool {
        let word = term.lowercased()
        if description.0.lowercased() == word { return true }
        if self == .sleepDisplay && word == "screen off" { return true }
        return CommandKeywords.defaults[rawValue].contains(word)
            && keywords[rawValue].contains { $0.lowercased() == word }
    }

    var description: (String, String, [String]) {
        switch self {
        case .lockScreen: ("Lock Screen", "lock", ["lock", "锁屏"])
        case .sleep: ("Sleep Mac", "powersleep", ["sleep", "休眠", "睡眠"])
        case .sleepDisplay:
            ("Sleep Displays", "display", ["displaysleep", "screen off", "息屏"])
        case .emptyTrash:
            ("Empty Trash", "trash", ["empty", "trash", "emptytrash", "清空回收站", "废纸篓"])
        case .toggleTheme:
            (
                "Toggle System Appearance", "circle.lefthalf.filled",
                ["toggle", "theme", "appearance", "切换主题", "外观"]
            )
        case .lightMode:
            ("Switch macOS to Light Mode", "sun.max", ["light", "light theme", "浅色", "亮色"])
        case .darkMode:
            ("Switch macOS to Dark Mode", "moon", ["dark", "dark theme", "深色", "暗色"])
        }
    }
}
