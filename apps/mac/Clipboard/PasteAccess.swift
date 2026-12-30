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

    @MainActor static func forTarget(_ target: NSRunningApplication) -> Self {
        guard !target.isTerminated, target != .current else { return .unavailable }
        let access = current
        guard access == .selectedApps else { return access }
        guard let id = target.bundleIdentifier, let key = air_ax_target_key() else { return .unavailable }
        let options = [key as String: id] as CFDictionary
        return AXIsProcessTrustedWithOptions(options) ? .selectedApps : .unavailable
    }
}

enum PasteMenu {
    enum Failure: Sendable {
        case unavailable, unconfirmed

        static func from(_ result: AXError) -> Self? {
            // A press can take effect even when the reply times out. Do not request a second paste.
            switch result {
            case .success: nil
            case .cannotComplete: .unconfirmed
            default: .unavailable
            }
        }
    }

    static func matches(identifier: String?, role: String?) -> Bool {
        // The shortcut can be remapped to a different command or removed altogether.
        role == kAXMenuItemRole && identifier == "paste:"
    }

    /// Read menu command metadata only. A slow app must not stall Air's UI.
    @concurrent static func press(
        in pid: pid_t, whileCurrent: @MainActor @Sendable () -> Bool
    ) async -> Failure? {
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
                return Failure.from(AXUIElementPerformAction(item, kAXPressAction as CFString))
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
