/// Presentation order is independent of shortcut registration and conflict resolution.
enum SettingsActionGroup: CaseIterable {
    case tools, filesAndWeb, devices, appsAndProcesses, system

    var title: String {
        switch self {
        case .tools: tr("Tools")
        case .filesAndWeb: tr("Files & Web")
        case .devices: tr("Devices")
        case .appsAndProcesses: tr("Apps & Processes")
        case .system: tr("System")
        }
    }

    private var ids: [String] {
        switch self {
        case .tools: ["clip", "=", "df", "sp", "ts", "ip"]
        case .filesAndWeb: ["open", "find", "google"]
        case .devices: ["in", "out", "audio"]
        case .appsAndProcesses: ["quit", "axe"]
        case .system:
            ["toggleTheme", "lightMode", "darkMode", "lockScreen", "sleepDisplay", "sleep", "emptyTrash"]
        }
    }

    func actions(in matches: [ShortcutAction]) -> [ShortcutAction] {
        ids.compactMap { id in matches.first { $0.id == id } }
    }
}
