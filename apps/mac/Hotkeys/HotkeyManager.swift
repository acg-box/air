import AppKit
import Carbon.HIToolbox

enum HotkeyError: LocalizedError {
    case invalid, standardCommand, duplicate, reserved, occupied
    case registration(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalid: tr("Use ⌃, ⌥ or ⌘ with a key, or press a function key.")
        case .standardCommand: tr("Air or macOS uses this shortcut. Choose another.")
        case .duplicate: tr("Another Air action uses this shortcut. Clear it first.")
        case .reserved:
            tr("macOS uses this shortcut. Choose another or change Keyboard Shortcuts in System Settings.")
        case .occupied: tr("Another app uses this shortcut. Clear it there or choose another.")
        case .registration(let code):
            tr("Air could not register this shortcut (%@). Try another.", String(code))
        }
    }
}

@MainActor
protocol HotkeyDriver: AnyObject {
    var onKey: ((UInt32) -> Void)? { get set }
    func register(_ shortcut: Hotkey, id: UInt32) throws
    func unregister(_ id: UInt32)
    func stop()
}

@MainActor
final class HotkeyManager {
    var onPress: ((String) -> Void)?
    var recording: ((Hotkey) -> Void)?

    private let driver: any HotkeyDriver
    private var bindings: [String: (shortcut: Hotkey, id: UInt32)] = [:]
    private var nextID: UInt32 = 0

    init(driver: any HotkeyDriver = CarbonHotkeyDriver()) {
        self.driver = driver
        driver.onKey = { [weak self] id in
            guard let self, let binding = bindings.first(where: { $0.value.id == id }) else {
                return
            }
            if let recording {
                recording(binding.value.shortcut)
            } else {
                onPress?(binding.key)
            }
        }
    }

    static func isSystemShortcut(_ key: Hotkey) -> Bool {
        CarbonHotkeyDriver.isReserved(key)
    }

    static func validate(_ shortcut: Hotkey) throws {
        guard shortcut.isValid else { throw HotkeyError.invalid }
        guard !shortcut.isStandardCommand else { throw HotkeyError.standardCommand }
    }

    func set(_ shortcut: Hotkey?, for action: String) throws {
        guard bindings[action]?.shortcut != shortcut else { return }
        if let shortcut {
            try Self.validate(shortcut)
            guard !bindings.values.contains(where: { $0.shortcut == shortcut }) else {
                throw HotkeyError.duplicate
            }
            // Reserve the replacement first. A conflict must leave the old key usable.
            nextID &+= 1
            try driver.register(shortcut, id: nextID)
        }
        if let old = bindings.removeValue(forKey: action) {
            driver.unregister(old.id)
        }
        if let shortcut { bindings[action] = (shortcut, nextID) }
    }

    func replaceAll(with shortcut: Hotkey, for action: String) throws {
        // Reuse a registration held by another Air action. Otherwise reserve it before clearing anything.
        let owner = bindings.first(where: { $0.value.shortcut == shortcut })?.key ?? action
        try set(shortcut, for: owner)
        let retained = bindings[owner]
        for (name, binding) in bindings where name != owner { driver.unregister(binding.id) }
        bindings.removeAll()
        bindings[action] = retained
    }

    func stop() {
        recording = nil
        bindings.removeAll()
        driver.stop()
    }

    isolated deinit { stop() }
}

@MainActor
private final class CarbonHotkeyDriver: HotkeyDriver {
    var onKey: ((UInt32) -> Void)?
    private var handler: EventHandlerRef?
    private var registrations: [UInt32: EventHotKeyRef] = [:]
    private nonisolated static let signature: OSType = 0x4149_5221  // AIR!

    func register(_ shortcut: Hotkey, id: UInt32) throws {
        guard !Self.isReserved(shortcut) else { throw HotkeyError.reserved }
        if handler == nil { try installHandler() }
        let identifier = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), shortcut.carbonModifiers, identifier,
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref
        )
        if status == eventHotKeyExistsErr { throw HotkeyError.occupied }
        guard status == noErr, let ref else { throw HotkeyError.registration(status) }
        registrations[id] = ref
    }

    func unregister(_ id: UInt32) {
        if let ref = registrations.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
    }

    func stop() {
        for ref in registrations.values { UnregisterEventHotKey(ref) }
        registrations.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    static func isReserved(_ key: Hotkey) -> Bool {
        var entries: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&entries) == noErr,
            let shortcuts = entries?.takeRetainedValue() as? [[String: Any]]
        else { return false }
        return shortcuts.contains { info in
            guard info[kHISymbolicHotKeyEnabled] as? Bool == true,
                info[kHISymbolicHotKeyCode] as? UInt16 == key.keyCode,
                let bits = info[kHISymbolicHotKeyModifiers] as? UInt32
            else { return false }
            return key.matchesSystemModifiers(bits)
        }
    }

    private func installHandler() throws {
        var type = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &key
            )
            guard status == noErr, key.signature == CarbonHotkeyDriver.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let driver = Unmanaged<CarbonHotkeyDriver>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { driver.onKey?(key.id) }
            return noErr
        }
        let status = InstallEventHandler(
            GetApplicationEventTarget(), callback, 1, &type,
            Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        guard status == noErr else { throw HotkeyError.registration(status) }
    }
}
