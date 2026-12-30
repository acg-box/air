import Foundation

// A message can outlive its original language. Keep the reason until the user dismisses it.
enum SettingsIssue {
    case login(Error)
    case clipboard(Error)
    case search
    case keyword(String, ShortcutAction)
    case shortcut(Hotkey, Error)
    case reset(Hotkey, Error)
    case privacy
    case unrecognized(String)
    case other(Error)

    var message: String {
        switch self {
        case .login(let error):
            tr(
                "Couldn’t change login items. Move Air to Applications and try again. %@",
                error.localizedDescription)
        case .clipboard(let error):
            tr("Can’t open clipboard history. %@", error.localizedDescription)
        case .search:
            tr("Air couldn’t update search. Check for duplicate keywords in Settings.")
        case .keyword(let word, let owner):
            tr("“%@” is in use by %@.", word, owner.title)
        case .shortcut(let key, let error):
            tr("%@ · %@", key.displayString, error.localizedDescription)
        case .reset(let key, let error):
            tr("Shortcuts unchanged. Couldn’t use %@. %@", key.displayString, error.localizedDescription)
        case .privacy:
            tr("Open System Settings and choose Privacy & Security.")
        case .unrecognized(let name):
            tr("Air could not identify %@. Choose an app with a bundle identifier.", name)
        case .other(let error):
            error.localizedDescription
        }
    }
}
