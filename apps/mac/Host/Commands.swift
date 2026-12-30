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
        let pinyin: [String]
        let app: Bool
        let priority: Int
        let uses: UInt32
        let recent: UInt64
    }

    private struct Catalog: Encodable {
        let items: [Candidate]
        let keywords: [String: String]
    }

    private var items = [String: ResultItem]()
    private var suggestions = [String]()
    private var usage = [String: Usage]()
    private let preferences: Preferences

    init(preferences: Preferences) { self.preferences = preferences }

    @discardableResult func remember(_ item: ResultItem) -> Bool {
        // Only learn launches and benign commands. A recent destructive
        // command must not become the default action in an empty field.
        guard preferences.learnSearch, items[item.id] != nil else { return false }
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
        if preferences.learnSearch, let saved = preferences.defaults.data(forKey: "learning") {
            usage = (try? JSONDecoder().decode([String: Usage].self, from: saved)) ?? [:]
        } else {
            usage.removeAll()
        }
        var candidates = [Candidate]()
        items.removeAll(keepingCapacity: true)

        func add(_ item: ResultItem, _ aliases: [String], _ priority: Int = 0, pinyin: [String] = []) {
            guard items[item.id] == nil else { return }
            items[item.id] = item
            let record = usage[item.id, default: Usage()]
            candidates.append(
                Candidate(
                    id: item.id, name: item.title, aliases: aliases, pinyin: pinyin,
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
                    id: "app." + app.id, title: app.name, badge: app.isRunning ? tr("Running") : "",
                    icon: .file(app.url), action: .launch(app)), app.aliases,
                favorites[app.bundleID ?? ""] ?? 0, pinyin: app.pinyin)
        }
        func command(
            _ id: String, _ title: String, _ symbol: String, _ aliases: [String],
            _ priority: Int = 0, action: Destination? = nil
        ) {
            add(
                ResultItem(
                    id: id, title: title, badge: preferences.label(id),
                    icon: .symbol(symbol), action: action ?? .input(preferences.keywords.prefix(for: id))),
                aliases, priority)
        }
        let priority = ["clip": 20, "in": 18, "toggleTheme": 17, "out": 15, "df": 1]
        for tool in preferences.keywordActions {
            command(
                tool.id, tool.launcherTitle, tool.symbol,
                tool.synonyms + [tool.title, tool.englishTitle, tool.englishLauncherTitle],
                priority[tool.id] ?? 0,
                action: SystemAction(rawValue: tool.id).map(Destination.system))
        }
        command(
            "settings", tr("Air Settings"), "gearshape",
            ["settings", "preferences"], action: .settings(.general))
        command(
            "appearanceSettings", tr("Appearance Settings"), "paintpalette",
            ["appearance settings", "glass", "liquid glass", "tint"], action: .settings(.appearance))
        command(
            "shortcuts", tr("Global Shortcuts"), "keyboard",
            ["shortcuts", "hotkeys", "keys"], action: .settings(.shortcuts))
        command(
            "keywords", tr("Command Keywords"), "tag",
            ["keywords", "prefixes"], action: .settings(.keywords))
        command(
            "permissions", tr("Permissions"), "lock.shield",
            ["permissions", "privacy", "accessibility", "automation"], action: .settings(.permissions))
        command(
            "searchSettings", tr("Search Settings"), "magnifyingglass",
            ["search settings", "ranking", "results"], action: .settings(.search))
        // Keep the first screen useful before Air has learned enough choices.
        // Prefer running apps, then tools and settings. Skip direct system actions.
        suggestions = apps.filter(\.isRunning).map { "app." + $0.id }
        suggestions += [
            "=", "open", "sp", "ts", "find", "audio", "ip", "google", "quit", "axe",
            "settings", "shortcuts", "keywords", "appearanceSettings", "searchSettings", "permissions",
        ]
        let catalog = Catalog(items: candidates, keywords: preferences.keywords.table)
        guard let data = try? JSONEncoder().encode(catalog), air_index(String(decoding: data, as: UTF8.self))
        else {
            preferences.settingsIssue = .search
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
                    detail: query.rounded ? tr("Copy rounded result") : tr("Copy result"),
                    icon: query.rounded ? .picture(Self.approximation) : .symbol("equal"),
                    action: .copy(result))
            ]
        }
        if let error = query.error, query.matches.isEmpty {
            return [
                .note(tr(error), tr("Edit the expression to try again."), symbol: "plus.forwardslash.minus")
            ]
        }
        if query.scope == "calculator" && !["=", "＝"].contains(query.term) {
            return [
                .note(
                    tr("Complete the expression"), tr("Type the next number or close the parentheses."),
                    symbol: "plus.forwardslash.minus")
            ]
        }
        if query.term.hasPrefix("=") || query.term.hasPrefix("＝") {
            return [
                .note(
                    tr("Enter an expression"), tr("Try 19.99 × 3, 15% of 80 or 255 to hex"),
                    symbol: "plus.forwardslash.minus")
            ]
        }
        var results = query.matches.compactMap { items[$0] }
        if query.term.isEmpty {
            let limit = preferences.resultLimit
            var seen = Set(query.matches)
            for id in suggestions {
                if results.count >= limit { break }
                if seen.insert(id).inserted, let item = items[id] { results.append(item) }
            }
            return Array(results.prefix(limit))
        }
        let assigned =
            results.first.map { first in
                preferences.keywords[first.id] == query.term.lowercased()
            } ?? false
        if !assigned, let url = Self.link(query.term),
            results.first?.id.hasPrefix("app.") != true || query.term.contains("://")
        {
            results.insert(
                ResultItem(
                    id: "url", title: query.term, detail: tr("Open in your default browser"),
                    icon: .symbol("globe"), action: .website(url)), at: 0)
        }
        if query.term.count < 2_048 {
            if DictionaryLookup.url(for: query.term) != nil {
                results.append(
                    ResultItem(
                        id: "dictionary", title: tr("Define “%@”", query.term), badge: tr("Dictionary"),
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
                id: "web", title: tr("Search Google for “%@”", term), badge: tr("Web Search"),
                icon: .symbol("globe"), action: .website(url))
        ]
    }
}

extension SystemAction {
    // A partial search or a newly assigned shorthand must not interrupt the session on one Return.
    func isExplicit(_ term: String, keywords: CommandKeywords = .defaults) -> Bool {
        let word = term.lowercased()
        if description.0.lowercased() == word || englishTitle.lowercased() == word { return true }
        return CommandKeywords.defaults[rawValue] == word && keywords[rawValue] == word
    }

    var englishTitle: String {
        switch self {
        case .lockScreen: "Lock Screen"
        case .sleep: "Sleep Mac"
        case .sleepDisplay: "Sleep Displays"
        case .emptyTrash: "Empty Trash"
        case .toggleTheme: "Toggle System Appearance"
        case .lightMode: "Switch macOS to Light Mode"
        case .darkMode: "Switch macOS to Dark Mode"
        }
    }

    var description: (String, String, [String]) {
        let title = tr(englishTitle)
        return switch self {
        case .lockScreen: (title, "lock", [])
        case .sleep: (title, "powersleep", [])
        case .sleepDisplay: (title, "display", ["screen off"])
        case .emptyTrash: (title, "trash", ["trash"])
        case .toggleTheme: (title, "circle.lefthalf.filled", ["theme", "appearance"])
        case .lightMode: (title, "sun.max", ["light theme"])
        case .darkMode: (title, "moon", ["dark theme"])
        }
    }
}
