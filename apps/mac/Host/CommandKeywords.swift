import Foundation

/// Stable action IDs let a user change a keyword without losing its hotkey or ranking.
struct CommandKeywords: Equatable {
    static let defaults: Self = {
        guard let result = air_default_keywords() else { preconditionFailure("Missing command keywords.") }
        defer { air_free(result) }
        let data = Data(bytes: result, count: strlen(result))
        guard let table = try? JSONDecoder().decode([String: [String]].self, from: data) else {
            preconditionFailure("Invalid command keywords.")
        }
        return Self(table: table)
    }()

    private static let storageKey = "command.keywords"
    private(set) var table: [String: [String]]

    private init(table: [String: [String]]) { self.table = table }

    init(defaults: UserDefaults) {
        self = .defaults
        guard let changed = defaults.object(forKey: Self.storageKey) as? [String: [String]] else { return }
        // Resolve all edits together so moving an alias between commands survives a restart.
        var next = table
        for (id, words) in changed where next[id] != nil {
            guard let valid = try? Self.validate(words, for: id) else { return }
            next[id] = valid
        }
        let words = next.values.flatMap { $0 }.map { $0.lowercased() }
        if Set(words).count == words.count { table = next }
    }

    subscript(_ id: String) -> [String] { table[id] ?? [] }

    func prefix(for id: String) -> String {
        guard let word = self[id].first else { return "" }
        return word == "=" ? word : word + " "
    }

    func replacing(_ id: String, with words: [String], actions: [ShortcutAction]) throws -> Self {
        guard table[id] != nil else { throw MacActionFailure("Choose a command first.") }
        let validated = try Self.validate(words, for: id)
        for word in validated {
            if let owner = actions.first(where: { action in
                action.id != id && self[action.id].contains { $0.lowercased() == word.lowercased() }
            }) {
                throw MacActionFailure(
                    "“\(word)” is in use by \(owner.title). Remove it there or choose another.")
            }
        }
        var updated = self
        updated.table[id] = validated
        return updated
    }

    private static func validate(_ words: [String], for id: String) throws -> [String] {
        if words.isEmpty {
            if id == "=" { return ["="] }
            if SystemAction(rawValue: id) != nil { return [] }
            throw MacActionFailure("Enter at least one keyword to open this tool.")
        }
        var seen = Set<String>()
        var result = [String]()
        for word in words {
            guard !word.isEmpty, word.count <= 64, !word.utf8.contains(0),
                !word.contains(where: { $0.isWhitespace || ",，、".contains($0) })
            else { throw MacActionFailure("Use a single word of up to 64 characters for each keyword.") }
            let lower = word.lowercased()
            if word != "=" || id != "=" {
                if ["/", "~", "'", "file://"].contains(where: lower.hasPrefix) {
                    throw MacActionFailure("“\(word)” starts a file search. Choose another keyword.")
                }
                if lower.hasPrefix("=") || lower.hasPrefix("＝") || word.allSatisfy(\.isNumber) {
                    throw MacActionFailure("“\(word)” is reserved for calculations. Choose another keyword.")
                }
            }
            if seen.insert(lower).inserted { result.append(word) }
        }
        return result
    }

    func save(to defaults: UserDefaults) {
        let changed = table.filter { $0.value != Self.defaults[$0.key] }
        if changed.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else {
            defaults.set(changed, forKey: Self.storageKey)
        }
    }
}

extension Preferences {
    var keywordActions: [ShortcutAction] { actions.filter { $0.id != ShortcutAction.openAir.id } }
}
