import SwiftUI

@MainActor func testConfirmationPreferences() {
    let defaults = MemoryDefaults()
    let rules = ConfirmationRule.allCases
    let settings = ConfirmationPreferences(defaults: defaults)
    precondition(settings.allEnabled && rules.allSatisfy { settings[$0] })
    for rule in rules {
        settings.binding(rule).wrappedValue = false
        let reopened = ConfirmationPreferences(defaults: defaults)
        precondition(!reopened.allEnabled && rules.filter { !reopened[$0] } == [rule])
        settings[rule] = true
    }

    defaults.set(false, forKey: "commands.confirmEmptyTrash")
    let upgraded = ConfirmationPreferences(defaults: defaults)
    precondition(rules.filter { !upgraded[$0] } == [.emptyTrash])
    for rule in rules { upgraded[rule] = false }
    precondition(!rules.contains { upgraded[$0] })
    upgraded.enableAll()
    precondition(ConfirmationPreferences(defaults: defaults).allEnabled)
    precondition(ConfirmationRule.rules(for: "axe") == [.quit, .forceQuit])
    precondition(ConfirmationRule.rules(for: "quit") == [.quit, .forceQuit])
    precondition(ConfirmationRule.rules(for: "emptyTrash") == [.emptyTrash])
    precondition(ConfirmationRule.rules(for: "toggleTheme").isEmpty)
    precondition(confirmationTitle("Reset…", required: true) == "Reset…")
    precondition(confirmationTitle("Zurücksetzen …", required: false) == "Zurücksetzen")
}
