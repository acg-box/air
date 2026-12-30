import AppKit
import CoreServices

enum DictionaryLookup {
    // Both services keep shared state. Serialize requests away from the text field.
    private static let service = Service()

    static func definition(for term: String) async -> String? {
        guard let word = normalized(term) else { return nil }
        return await service.definition(word)
    }

    @MainActor static func suggestions(for term: String) async -> [String] {
        guard let word = normalized(term) else { return [] }
        // Initialize AppKit's shared checker on the main thread before queuing work.
        _ = NSSpellChecker.shared
        return await service.suggestions(word)
    }

    @MainActor static func open(_ term: String) async throws {
        guard let url = url(for: term) else {
            throw MacActionFailure(tr("Enter a word or a short phrase."))
        }
        let app = URL(fileURLWithPath: "/System/Applications/Dictionary.app")
        let configuration = NSWorkspace.OpenConfiguration()
        _ = try await NSWorkspace.shared.open(
            [url], withApplicationAt: app, configuration: configuration
        )
    }

    static func url(for term: String) -> URL? {
        guard let word = normalized(term),
            let encoded = word.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        else { return nil }
        return URL(string: "dict://\(encoded)", encodingInvalidCharacters: false)
    }

    // Dictionary Services can flatten headings, numbered senses, and bullets into one line.
    // Format the preview only. Copy still returns the original definition.
    static func preview(_ source: String) -> String {
        source.replacingOccurrences(
            of: #" (PHRASES|PHRASAL VERBS|ORIGIN|DERIVATIVES|USAGE) "#, with: "\n$1\n",
            options: .regularExpression
        ).replacingOccurrences(
            of: #"(?<=\])(?=\p{L})| (?=• )|(?<=\.) (?=[1-9]\d? )"#, with: "\n",
            options: .regularExpression
        ).replacingOccurrences(
            of: #" (noun|adjective|adverb|verb|pronoun|preposition) (?=1 )"#,
            with: " $1\n", options: .regularExpression)
    }

    private static func normalized(_ term: String) -> String? {
        let word = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, word.utf16.count <= 512,
            word.rangeOfCharacter(from: .controlCharacters) == nil
        else { return nil }
        return word
    }

    private actor Service {
        func definition(_ word: String) -> String? {
            guard !Task.isCancelled else { return nil }
            let text = word as CFString
            let range = CFRange(location: 0, length: CFStringGetLength(text))
            guard let result = DCSCopyTextDefinition(nil, text, range) else { return nil }
            let value = (result.takeRetainedValue() as String)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }

        func suggestions(_ word: String) -> [String] {
            guard !Task.isCancelled else { return [] }
            let checker = NSSpellChecker.shared
            let range = NSRange(word.startIndex..., in: word)
            let guesses =
                checker.guesses(
                    forWordRange: range, in: word, language: nil, inSpellDocumentWithTag: 0
                ) ?? []
            let completions =
                checker.completions(
                    forPartialWordRange: range, in: word, language: nil, inSpellDocumentWithTag: 0
                ) ?? []
            var seen = Set([word.lowercased()])
            var result = [String]()
            for suggestion in guesses + completions {
                guard seen.insert(suggestion.lowercased()).inserted else { continue }
                result.append(suggestion)
                if result.count == 8 { break }
            }
            return result
        }
    }
}
