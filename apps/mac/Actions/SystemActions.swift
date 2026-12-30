import Darwin
import Foundation
import IOKit.pwr_mgt

enum SystemAction: String, CaseIterable, Sendable {
    case lockScreen, sleep, sleepDisplay, emptyTrash, toggleTheme, darkMode, lightMode
}

struct MacActionFailure: LocalizedError {
    let message: String
    let automationTarget: AutomationTarget?

    init(_ message: String, automationTarget: AutomationTarget? = nil) {
        self.message = message
        self.automationTarget = automationTarget
    }

    var errorDescription: String? { message }
}

enum SystemActions {
    // Keep AppleScript serial without making a lock request wait on a Finder dialog.
    private static let automation = DispatchQueue(label: "Air.Automation", qos: .userInitiated)

    static func perform(_ action: SystemAction) async throws {
        try Task.checkCancellation()
        switch action {
        case .lockScreen:
            try await run(lockScreen)
        case .sleep:
            try await run(sleepMac)
        case .sleepDisplay:
            try await run(sleepDisplay)
        case .emptyTrash, .toggleTheme, .darkMode, .lightMode:
            try await run(on: automation) { try automate(action) }
        }
    }

    private static func run(
        on queue: DispatchQueue = .global(qos: .userInitiated),
        _ operation: @escaping @Sendable () throws -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: operation)) }
        }
    }

    private static func lockScreen() throws {
        // Direct distribution only. Apple does not provide a public lock-screen API.
        // Resolve the login framework at the point of use so a missing symbol fails visibly.
        let unavailable = MacActionFailure(tr("Air can’t lock this Mac. Press Control–Command–Q."))
        let path = "/System/Library/PrivateFrameworks/login.framework/Versions/Current/login"
        guard let library = dlopen(path, RTLD_LOCAL | RTLD_LAZY) else { throw unavailable }
        defer { dlclose(library) }
        guard let symbol = dlsym(library, "SACLockScreenImmediate") else { throw unavailable }
        let lock = unsafeBitCast(symbol, to: (@convention(c) () -> Void).self)
        // The function has no success result. Observe the session before sending the request.
        let center = DistributedNotificationCenter.default()
        let locked = DispatchSemaphore(value: 0)
        let observer = center.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { _ in locked.signal() }
        defer { center.removeObserver(observer) }
        lock()
        guard locked.wait(timeout: .now() + 2) == .success else {
            throw MacActionFailure(tr("Air couldn’t confirm the lock. Press Control–Command–Q."))
        }
    }

    private static func sleepMac() throws {
        let connection = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard connection != 0 else {
            throw MacActionFailure(tr("Power management is unavailable. Use Sleep in the Apple menu."))
        }
        defer { IOServiceClose(connection) }
        guard IOPMSleepSystem(connection) == kIOReturnSuccess else {
            throw MacActionFailure(tr("macOS refused the sleep request. Try Sleep in the Apple menu."))
        }
    }

    private static func sleepDisplay() throws {
        let request = Process()
        let diagnostics = Pipe()
        request.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        request.arguments = ["displaysleepnow"]
        request.standardInput = FileHandle.nullDevice
        request.standardOutput = FileHandle.nullDevice
        request.standardError = diagnostics
        try request.run()
        // pmset can report a display error on stderr yet exit with status zero.
        let output = diagnostics.fileHandleForReading.readDataToEndOfFile()
        request.waitUntilExit()
        guard request.terminationReason == .exit, request.terminationStatus == 0, output.isEmpty else {
            throw MacActionFailure(tr("macOS could not put the displays to sleep."))
        }
    }

    // All commands are fixed. Nothing from the search field becomes AppleScript source.
    static func script(for action: SystemAction) -> String? {
        let mode: String
        switch action {
        case .emptyTrash:
            return #"tell application id "\#(AutomationTarget.finder.rawValue)" to empty the trash"#
        case .toggleTheme:
            mode = "not dark mode"
        case .darkMode:
            mode = "true"
        case .lightMode:
            mode = "false"
        default:
            return nil
        }
        return """
            tell application id "\(AutomationTarget.systemEvents.rawValue)"
                tell appearance preferences to set dark mode to \(mode)
            end tell
            """
    }

    private static func automate(_ action: SystemAction) throws {
        guard let source = script(for: action), let script = NSAppleScript(source: source) else {
            throw MacActionFailure(tr("Could not prepare this command."))
        }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        guard let error else { return }
        let code = error[NSAppleScript.errorNumber] as? Int ?? 0
        throw automationError(for: action, code: code)
    }

    static func automationError(for action: SystemAction, code: Int) -> MacActionFailure {
        let target: AutomationTarget = action == .emptyTrash ? .finder : .systemEvents
        switch code {
        case -1_743, -1_744:
            return MacActionFailure(
                tr(
                    "Allow Air to control %@ in System Settings → Privacy & Security → Automation.",
                    target.name),
                automationTarget: target)
        case -128:
            return MacActionFailure(tr("The command was canceled."))
        case -1_712:
            return MacActionFailure(tr("Check %@ for a pending dialog before you retry.", target.name))
        default:
            return MacActionFailure(tr("%@ could not complete this command (%@).", target.name, String(code)))
        }
    }
}
