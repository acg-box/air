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
    case symbol(String, NSColor)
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

    static func note(_ title: String, _ detail: String = "", symbol: String = "magnifyingglass") -> ResultItem
    {
        ResultItem(
            id: "note", title: title, detail: detail, icon: .symbol(symbol, .secondaryLabelColor),
            action: .none)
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
                    id: "app." + app.id, title: app.name, badge: app.isRunning ? "Running" : "Application",
                    icon: .file(app.url), action: .launch(app)), app.aliases,
                favorites[app.bundleID ?? ""] ?? 0)
        }
        func command(
            _ id: String, _ title: String, _ symbol: String, _ color: NSColor, _ aliases: [String],
            _ priority: Int = 0, action: Destination? = nil
        ) {
            let key = preferences.label(id)
            add(
                ResultItem(
                    id: id, title: title, badge: key.isEmpty ? aliases.first ?? "" : key,
                    icon: .symbol(symbol, color), action: action ?? .input(id == "=" ? "=" : id + " ")),
                [id] + aliases, priority)
        }
        command(
            "clip", "Clipboard History", "clipboard.fill", .systemIndigo,
            ["clipboard", "history", "paste", "剪贴板"], 20)
        command(
            "in", "Audio Input", "mic.fill", .systemPink, ["microphone", "mic", "sound input", "麦克风", "输入"],
            18)
        command(
            "out", "Audio Output", "speaker.wave.2.fill", .systemBlue,
            ["speakers", "sound output", "耳机", "输出"], 15)
        command(
            "axe", "Quit a Process", "xmark.app.fill", .systemRed,
            ["kill", "processes", "force quit", "结束进程"])
        command("df", "Define a Word", "book.closed.fill", .systemRed, ["dictionary", "define", "查词", "词典"])
        command("sp", "Check Spelling", "textformat.abc", .systemMint, ["spell", "拼写"])
        command("=", "Calculate", "plus.forwardslash.minus", .systemOrange, ["calculator", "math", "计算器"])
        command("open", "Search Files", "folder.fill", .systemBlue, ["files", "find", "文件"])
        command("ts", "Convert Timestamp", "clock.fill", .systemPurple, ["timestamp", "unix", "时间戳"])
        command("ip", "Local IP Addresses", "network", .systemTeal, ["address", "network", "ip地址"])
        command(
            "settings", "Air Settings", "gearshape.fill", .secondaryLabelColor,
            ["settings", "preferences", "设置"], action: .settings(.general))
        command(
            "shortcuts", "Global Shortcuts", "keyboard", .systemBlue,
            ["hotkeys", "keys", "快捷键"], action: .settings(.shortcuts))
        for action in SystemAction.allCases {
            let (title, symbol, color, aliases) = action.description
            command(
                action.rawValue, title, symbol, color, aliases,
                action == .toggleTheme ? 17 : 0, action: .system(action))
        }
        if let data = try? JSONEncoder().encode(candidates) {
            _ = air_index(String(decoding: data, as: UTF8.self))
        }
    }

    private static let approximation = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
        let mark = NSAttributedString(
            string: "≈",
            attributes: [
                .font: NSFont.systemFont(ofSize: 27, weight: .medium),
                .foregroundColor: NSColor.systemOrange,
            ])
        let size = mark.size()
        mark.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        return true
    }

    func results(for query: Query) -> [ResultItem] {
        if let result = query.value {
            return [
                ResultItem(
                    id: "answer", title: result,
                    detail: query.rounded ? "Copy rounded result" : "Copy result",
                    icon: query.rounded ? .picture(Self.approximation) : .symbol("equal", .systemOrange),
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
        if let url = Self.link(query.term),
            results.first?.id.hasPrefix("app.") != true || query.term.contains("://")
        {
            results.insert(
                ResultItem(
                    id: "url", title: query.term, detail: "Open in your default browser",
                    icon: .symbol("globe", .systemBlue), action: .website(url)), at: 0)
        }
        if !query.term.isEmpty, query.term.count < 2_048 {
            if DictionaryLookup.url(for: query.term) != nil {
                results.append(
                    ResultItem(
                        id: "dictionary", title: "Define “\(query.term)”", badge: "Dictionary",
                        icon: .symbol("book.closed", .systemRed), action: .input("df " + query.term)))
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
                icon: .symbol("globe", .systemBlue), action: .website(url))
        ]
    }
}

extension SystemAction {
    fileprivate var description: (String, String, NSColor, [String]) {
        switch self {
        case .lockScreen: ("Lock Screen", "lock.fill", .systemBlue, ["lock", "锁屏"])
        case .sleep: ("Sleep Mac", "powersleep", .systemIndigo, ["sleep", "休眠", "睡眠"])
        case .sleepDisplay:
            ("Sleep Displays", "display", .systemIndigo, ["displaysleep", "screen off", "息屏"])
        case .emptyTrash:
            ("Empty Trash", "trash.fill", .systemRed, ["empty", "trash", "emptytrash", "清空回收站", "废纸篓"])
        case .toggleTheme:
            (
                "Toggle System Appearance", "circle.lefthalf.filled", .systemPurple,
                ["toggle", "theme", "appearance", "切换主题", "外观"]
            )
        case .lightMode:
            (
                "Switch macOS to Light Mode", "sun.max.fill", .systemOrange,
                ["light", "light theme", "浅色", "亮色"]
            )
        case .darkMode:
            ("Switch macOS to Dark Mode", "moon.fill", .systemIndigo, ["dark", "dark theme", "深色", "暗色"])
        }
    }
}
