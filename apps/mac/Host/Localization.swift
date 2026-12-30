import Foundation
import Synchronization

enum InterfaceLanguage: String, CaseIterable {
    case system = ""
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case japanese = "ja"
    case korean = "ko"
    case spanish = "es"
    case french = "fr"
    case german = "de"

    private static let preferenceKey = "interfaceLanguage"

    var name: String {
        switch self {
        case .system: tr("Follow System")
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .japanese: "日本語"
        case .korean: "한국어"
        case .spanish: "Español"
        case .french: "Français"
        case .german: "Deutsch"
        }
    }

    init(defaults: UserDefaults) {
        self = Self(rawValue: defaults.string(forKey: Self.preferenceKey) ?? "") ?? .system
    }

    func save(to defaults: UserDefaults) {
        if self == .system {
            defaults.removeObject(forKey: Self.preferenceKey)
        } else {
            defaults.set(rawValue, forKey: Self.preferenceKey)
        }
    }

    func resolvedCode(for preferences: [String] = Locale.preferredLanguages) -> String {
        guard self == .system else { return rawValue }
        let codes = Self.allCases.filter { $0 != .system }.map(\.rawValue)
        return Bundle.preferredLocalizations(from: codes, forPreferences: preferences).first
            ?? Self.english.rawValue
    }
}

// AppKit and background providers share the same snapshot when the user switches languages.
enum AirL10n {
    private struct Resources: Sendable {
        let bundle: Bundle
        let locale: Locale

        init(_ language: InterfaceLanguage) {
            let code = language.resolvedCode()
            let directory = AirL10n.resourceDirectory?.appending(path: code + ".lproj")
            bundle = directory.flatMap(Bundle.init(url:)) ?? .main
            locale = language == .system ? .current : Locale(identifier: code)
        }
    }

    static var resourceDirectory: URL? {
        #if AIR_TESTS
            if let path = ProcessInfo.processInfo.environment["AIR_TEST_RESOURCES"] {
                return URL(filePath: path, directoryHint: .isDirectory)
            }
        #endif
        return Bundle.main.resourceURL
    }

    private static let active = Mutex(Resources(InterfaceLanguage(defaults: .standard)))
    static var locale: Locale { active.withLock { $0.locale } }

    static func select(_ language: InterfaceLanguage) {
        let resources = Resources(language)
        active.withLock { $0 = resources }
    }

    static func string(_ key: String, arguments: [String]) -> String {
        let resources = active.withLock { $0 }
        let format = resources.bundle.localizedString(forKey: key, value: key, table: nil)
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: resources.locale, arguments: arguments)
    }
}

func tr(_ key: String, _ arguments: String...) -> String {
    AirL10n.string(key, arguments: arguments)
}
