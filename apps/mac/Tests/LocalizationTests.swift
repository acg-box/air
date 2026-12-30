import AppKit

extension NativeTests {
    @MainActor static func testLocalization() throws {
        defer { AirL10n.select(.english) }
        let defaults = MemoryDefaults()
        precondition(InterfaceLanguage(defaults: defaults) == .system)
        defaults.set("unknown", forKey: "interfaceLanguage")
        precondition(InterfaceLanguage(defaults: defaults) == .system)
        for (tags, expected) in [
            (["zh-TW"], "zh-Hant"), (["zh-HK"], "zh-Hant"), (["zh-CN"], "zh-Hans"),
            (["es-MX"], "es"), (["pt-BR", "fr-CA"], "fr"), (["sv-SE"], "en"),
        ] {
            let code = InterfaceLanguage.system.resolvedCode(for: tags)
            precondition(code == expected, "Unexpected locale \(code) for \(tags)")
        }

        let english = try catalog("en")
        try checkCatalogCoverage(english)
        for language in InterfaceLanguage.allCases where language != .system {
            language.save(to: defaults)
            precondition(InterfaceLanguage(defaults: defaults) == language)
            AirL10n.select(language)
            let translations = try catalog(language.rawValue)
            precondition(english.keys == translations.keys)
            for (key, value) in translations {
                precondition(!value.isEmpty && tr(key) == value, "\(language): \(key)")
                let count = key.components(separatedBy: "%@").count - 1
                guard count > 0 else { continue }
                let markers = (0..<count).map { "arg-\($0)%" }
                let translated = AirL10n.string(key, arguments: markers)
                precondition(markers.allSatisfy { translated.contains($0) }, "\(language): \(key)")
            }
            let info = try catalog(language.rawValue, name: "InfoPlist")
            precondition(info["NSAppleEventsUsageDescription"]?.isEmpty == false)
        }

        InterfaceLanguage.system.save(to: defaults)
        precondition(defaults.object(forKey: "interfaceLanguage") == nil)
        try testLiveLanguageChange()
    }

    private static func checkCatalogCoverage(_ english: [String: String]) throws {
        let mac = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let files = FileManager.default
        var keys = Set<String>()
        for directory in try files.contentsOfDirectory(at: mac, includingPropertiesForKeys: nil)
        where directory.lastPathComponent != "Tests" && directory.hasDirectoryPath {
            for url in try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                for match in source.matches(of: #/\btr\(\s*"([^"]+)"/#) {
                    keys.insert(String(match.1))
                }
            }
        }
        // The Rust calculator sends stable English error messages across the C boundary.
        let core = mac.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "packages/air-core/src/calculator.rs")
        let source = try String(contentsOf: core, encoding: .utf8)
        for match in source.matches(of: #/Problem::Invalid\(\s*"([^"]+)"/#) {
            keys.insert(String(match.1))
        }
        let missing = keys.subtracting(english.keys)
        precondition(keys.contains("Language") && missing.isEmpty, "Missing translations for \(missing)")
    }

    private static func catalog(_ code: String, name: String = "Localizable") throws -> [String: String] {
        let url = AirL10n.resourceDirectory!.appending(path: "\(code).lproj/\(name).strings")
        let data = try Data(contentsOf: url)
        let table = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let strings = table as? [String: String] else {
            preconditionFailure("Invalid strings table at \(url)")
        }
        return strings
    }

    @MainActor private static func testLiveLanguageChange() throws {
        let directory = URL.temporaryDirectory.appending(path: "AirLanguage-\(UUID())")
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
        let preferences = Preferences(defaults: MemoryDefaults(), directory: directory, pasteboard: board)
        let commands = Commands(preferences: preferences)
        preferences.onUpdate = { commands.update([]) }
        defer {
            preferences.onUpdate = nil
            preferences.history?.stop()
        }
        let action = preferences.actions.first { $0.id == "df" }!
        let keywords = preferences.keywords
        let english = try catalog("en")
        for command in preferences.actions {
            precondition(english[command.englishTitle] != nil, command.id)
            precondition(english[command.englishLauncherTitle] != nil, command.id)
        }
        preferences.conflicts["search"] = HotkeyError.occupied
        preferences.settingsIssue = .reset(.commandSpace, HotkeyError.occupied)
        for language in [InterfaceLanguage.simplifiedChinese, .german, .japanese, .english] {
            preferences.language = language
            precondition(InterfaceLanguage(defaults: preferences.defaults) == language)
            precondition(preferences.keywords == keywords && action.title == tr("Dictionary"))
            precondition((action.title == "Dictionary") == (language == .english))
            let issue = HotkeyError.occupied.localizedDescription
            precondition(preferences.conflicts["search"]?.localizedDescription == issue)
            precondition(preferences.settingsMessage?.contains(issue) == true)
            let first = commands.results(for: .parse("df")).first
            precondition(first?.id == "df" && first?.title == tr("Define a Word"))
            precondition(Query.parse("df 空气").scope == "dictionary")
            precondition(Query.parse("define air").scope == "dictionary")
            precondition(Query.parse("查词 air").scope != "dictionary")
            precondition(Query.parse("em").matches.first == "emptyTrash")
            precondition(Query.parse("1/0").error != nil)
            let error = commands.results(for: .parse("1/0")).first
            precondition(error?.title == tr("Cannot divide by zero."))
            precondition(ShortcutFilter(text: action.title).matches(action, shortcut: nil))
        }
    }
}
