import Foundation
import Observation

enum ConfirmationRule: String, CaseIterable {
    case quit, forceQuit, emptyTrash
    case lockScreen, sleep, sleepDisplay
    case clearClipboard, reduceClipboard
    case forgetDevice, clearDevices, reduceDevices, resetDevices
    case resetLearning, resetKeywords, resetShortcuts

    fileprivate var key: String {
        // Build 23 already stored the Trash choice under this key.
        self == .emptyTrash ? "commands.confirmEmptyTrash" : "confirmations." + rawValue
    }
}

@MainActor @Observable
final class ConfirmationPreferences {
    private let defaults: UserDefaults
    private var skipped: Set<ConfirmationRule>

    init(defaults: UserDefaults) {
        self.defaults = defaults
        skipped = Set(ConfirmationRule.allCases.filter { defaults.object(forKey: $0.key) as? Bool == false })
    }

    subscript(rule: ConfirmationRule) -> Bool {
        get { !skipped.contains(rule) }
        set {
            if newValue { skipped.remove(rule) } else { skipped.insert(rule) }
            defaults.set(newValue, forKey: rule.key)
        }
    }

    var allEnabled: Bool { skipped.isEmpty }

    func enableAll() {
        for rule in skipped { self[rule] = true }
    }
}
