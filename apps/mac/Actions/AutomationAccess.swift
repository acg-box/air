import CoreServices
import Foundation

enum AutomationTarget: String, CaseIterable, Sendable {
    case finder = "com.apple.finder"
    case systemEvents = "com.apple.systemevents"

    var name: String {
        switch self {
        case .finder: "Finder"
        case .systemEvents: "System Events"
        }
    }
}

enum AutomationAccess: Equatable, Sendable {
    case allowed, denied, notDetermined, unknown

    init(status: OSStatus) {
        switch status {
        case noErr: self = .allowed
        case OSStatus(errAEEventNotPermitted): self = .denied
        case OSStatus(errAEEventWouldRequireUserConsent): self = .notDetermined
        default: self = .unknown
        }
    }

    // A bundle address does not launch the target. If it is not running, the check
    // returns procNotFound. Only an explicit command can ask the user for access.
    @concurrent static func current(for target: AutomationTarget) async -> Self {
        guard !Task.isCancelled else { return .unknown }
        let descriptor = NSAppleEventDescriptor(bundleIdentifier: target.rawValue)
        return withExtendedLifetime(descriptor) {
            guard let address = descriptor.aeDesc else { return .unknown }
            let wildcard = OSType(typeWildCard)
            return Self(status: AEDeterminePermissionToAutomateTarget(address, wildcard, wildcard, false))
        }
    }
}
