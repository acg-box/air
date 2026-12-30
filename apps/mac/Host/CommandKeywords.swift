import Foundation

/// Stable action IDs let a user change a keyword without losing its hotkey or ranking.
struct CommandKeywords: Equatable {
    static let defaults: Self = {
        guard let result = air_default_keywords() else { preconditionFailure("Missing command keywords.") }
        defer { air_free(result) }
        let data = Data(bytes: result, count: strlen(result))
        guard let table = try? JSONDecoder().decode([String: String].self, from: data) else {
            preconditionFailure("Invalid command keywords.")
        }
        return Self(table: table)
    }()

    private static let storageKey = "command.keywords"
    static let disabledKey = "command.disabled"
    private(set) var table: [String: String]

    private init(table: [String: String]) { self.table = table }

    static func disabledIDs(in defaults: UserDefaults) -> Set<String> {
        let saved = defaults.object(forKey: disabledKey) as? [String] ?? []
        return Set(saved).intersection(Self.defaults.table.keys)
    }

    init(defaults: UserDefaults) {
        self = .defaults
        guard let saved = defaults.object(forKey: Self.storageKey) else { return }
        var next = table
        // Another command may already use the new default for Quit a Process.
        // Reserve saved assignments before assigning that default.
        next["axe"] = nil
        var migrate = false
        if let changes = saved as? [String: String] {
            for (id, word) in changes where table[id] != nil {
                guard let valid = try? Self.validate(word, for: id) else { return }
                next[id] = valid
            }
        } else if let legacy = saved as? [String: [String]] {
            // Build 10 stored ordered lists. Keep the first usable keyword for each command.
            migrate = true
            for (id, words) in legacy where table[id] != nil {
                next[id] = words.lazy.compactMap { try? Self.validate($0, for: id) }.first
            }
        } else {
            return
        }
        // Apply moves together so two commands can exchange keywords across a restart.
        let disabled = Self.disabledIDs(in: defaults)
        let active = next.filter { !disabled.contains($0.key) }
        var reserved = Set(active.values)
        guard reserved.count == active.count else { return }
        for id in table.keys.sorted() where next[id] == nil {
            let base = self[id]
            var word = base
            var suffix = 2
            while !disabled.contains(id) && !reserved.insert(word).inserted {
                word = base + String(suffix)
                suffix += 1
                migrate = true
            }
            next[id] = word
        }
        table = next
        if migrate { save(to: defaults) }
    }

    subscript(_ id: String) -> String { table[id] ?? "" }

    func prefix(for id: String) -> String {
        let word = self[id]
        return word.isEmpty || word == "=" ? word : word + " "
    }

    func replacing(_ id: String, with word: String, actions: [ShortcutAction]) throws -> Self {
        guard table[id] != nil else { throw MacActionFailure(tr("Choose a command first.")) }
        let keyword = try Self.validate(word, for: id)
        if let owner = owner(of: keyword, excluding: id, among: actions) {
            throw MacActionFailure(tr("“%@” is in use by %@.", keyword, owner.title))
        }
        var updated = self
        updated.table[id] = keyword
        return updated
    }

    func owner(of keyword: String, excluding id: String, among actions: [ShortcutAction]) -> ShortcutAction? {
        actions.first { $0.id != id && self[$0.id] == keyword }
    }

    private static func validate(_ word: String, for id: String) throws -> String {
        let token = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw MacActionFailure(tr("Enter a keyword.")) }
        if id == "=" && token == "=" { return token }
        guard token.utf8.count <= 32, token.utf8.allSatisfy({ $0 < 128 }),
            token.wholeMatch(of: /[A-Za-z][A-Za-z0-9_-]*/) != nil
        else {
            throw MacActionFailure(
                tr("Start with an English letter. Use up to 32 letters, digits, hyphens or underscores."))
        }
        return token.lowercased()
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
    var activeCommands: [ShortcutAction] { keywordActions.filter { isCommandEnabled($0.id) } }
}
