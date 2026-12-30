import AppKit
import ApplicationServices

/// A grant for one app does not authorize synthesized keystrokes.
enum PasteAccess {
    case unavailable, selectedApps, keyboard

    static var current: Self {
        if CGPreflightPostEventAccess() { return .keyboard }
        if air_ax_target_key() != nil, AXIsProcessTrusted() { return .selectedApps }
        return .unavailable
    }

    @MainActor static func openSettings() -> Bool {
        let pane =
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
        guard let url = URL(string: pane) else { return false }
        return NSWorkspace.shared.open(url)
    }
}

enum PasteFocus { case ready, waiting, air, lost }

@MainActor protocol PasteTarget: Sendable {
    var name: String { get }
    var access: PasteAccess { get }
    func requestAccess()
    var focus: PasteFocus { get }
    func reactivate()
    func send(_ access: PasteAccess, whileCurrent: @MainActor @Sendable () -> Bool) async -> PasteFailure?
}

@MainActor struct ApplicationPasteTarget: PasteTarget {
    private let app: NSRunningApplication
    private static var prompted = Set<String>()

    static func capture(for board: NSPasteboard) -> Self? {
        guard board.name == .general, let app = NSWorkspace.shared.frontmostApplication,
            app != .current, !app.isTerminated
        else { return nil }
        return Self(app: app)
    }

    var name: String { app.localizedName ?? app.bundleIdentifier ?? tr("Application") }

    var access: PasteAccess {
        guard !app.isTerminated else { return .unavailable }
        if CGPreflightPostEventAccess() { return .keyboard }
        guard let id = app.bundleIdentifier, let key = air_ax_target_key() else { return .unavailable }
        return AXIsProcessTrustedWithOptions([key as String: id] as CFDictionary)
            ? .selectedApps : .unavailable
    }

    func requestAccess() {
        // Prompts are asynchronous. Never replay an old selection after a grant.
        guard !app.isTerminated else { return }
        if #available(macOS 27.3, *) {
            guard let id = app.bundleIdentifier, let key = air_ax_target_key(),
                Self.prompted.insert(id).inserted
            else { return }
            let options: [String: Any] = [
                key as String: id, air_ax_prompt_key() as String: true,
            ]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        } else if Self.prompted.insert("").inserted {
            _ = CGRequestPostEventAccess()
        }
    }

    var focus: PasteFocus {
        guard !app.isTerminated else { return .lost }
        guard let front = NSWorkspace.shared.frontmostApplication else { return .waiting }
        if front == app { return app.isActive ? .ready : .waiting }
        guard front == .current else { return .lost }
        return NSApp.isActive ? .air : .waiting
    }

    func reactivate() {
        if focus == .air { _ = app.activate(options: []) }
    }

    func send(
        _ access: PasteAccess, whileCurrent: @MainActor @Sendable () -> Bool
    ) async -> PasteFailure? {
        if access == .selectedApps {
            return await PasteMenu.press(in: app.processIdentifier, whileCurrent: whileCurrent)
        }
        guard access == .keyboard, let key = Hotkey.pasteKeyCode,
            let source = CGEventSource(stateID: .privateState),
            let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false),
            whileCurrent()
        else { return .unavailable }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(app.processIdentifier)
        up.postToPid(app.processIdentifier)
        return nil
    }
}

enum PasteFailure: Equatable, Sendable {
    case unavailable, unconfirmed, lostFocus
    case permission(String)

    static func from(_ result: AXError) -> Self? {
        // A press can take effect even when the reply times out. Do not request a second paste.
        switch result {
        case .success: nil
        case .cannotComplete: .unconfirmed
        default: .unavailable
        }
    }
}

enum PasteMenu {
    static func matches(identifier: String?, role: String?) -> Bool {
        // The shortcut can be remapped to a different command or removed altogether.
        role == kAXMenuItemRole && identifier == "paste:"
    }

    /// Read menu command metadata only. A slow app must not stall Air's UI.
    @concurrent static func press(
        in pid: pid_t, whileCurrent: @MainActor @Sendable () -> Bool
    ) async -> PasteFailure? {
        let app = AXUIElementCreateApplication(pid)
        let deadline = ContinuousClock.now + .milliseconds(500)
        guard let bar: AXUIElement = attribute(app, kAXMenuBarAttribute) else { return .unavailable }
        for heading in children(bar).prefix(16) {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return .unavailable }
            guard let menu = children(heading).first else { continue }
            for item in children(menu).prefix(96) {
                guard !Task.isCancelled, ContinuousClock.now < deadline else { return .unavailable }
                guard let id: String = attribute(item, kAXIdentifierAttribute),
                    matches(identifier: id, role: attribute(item, kAXRoleAttribute)),
                    attribute(item, kAXEnabledAttribute) == true
                else { continue }
                var owner: pid_t = 0
                guard AXUIElementGetPid(item, &owner) == .success, owner == pid,
                    await whileCurrent(), !Task.isCancelled, ContinuousClock.now < deadline
                else { return .unavailable }
                return PasteFailure.from(AXUIElementPerformAction(item, kAXPressAction as CFString))
            }
        }
        return .unavailable
    }

    private static func children(_ item: AXUIElement) -> [AXUIElement] {
        guard let values: [AXUIElement] = attribute(item, kAXChildrenAttribute),
            values.allSatisfy({ CFGetTypeID($0) == AXUIElementGetTypeID() })
        else { return [] }
        return values
    }

    private static func attribute<Value>(_ item: AXUIElement, _ name: String) -> Value? {
        AXUIElementSetMessagingTimeout(item, 0.15)
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, name as CFString, &result) == .success else { return nil }
        guard let result else { return nil }
        // A Swift cast alone does not check the concrete type of a Core Foundation object.
        if Value.self == AXUIElement.self && CFGetTypeID(result) != AXUIElementGetTypeID() { return nil }
        return result as? Value
    }
}
