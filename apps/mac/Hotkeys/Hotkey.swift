import AppKit
import Carbon.HIToolbox

/// Save the physical key, independent of the current input language.
struct Hotkey: Codable, Hashable, Sendable {
    static let commandSpace = Self(keyCode: UInt16(kVK_Space), modifiers: .command)
    static let optionSpace = Self(keyCode: UInt16(kVK_Space), modifiers: .option)

    let keyCode: UInt16
    private let flags: UInt
    private static let supported: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        // Navigation and function keys add Fn even if the user did not press it.
        // Keep a real Fn modifier invalid instead of silently assigning a different shortcut.
        let supported =
            Self.synthesizesFunction(Int(keyCode))
            ? Self.supported : Self.supported.union(.function)
        flags = modifiers.intersection(supported).rawValue
    }

    var modifiers: NSEvent.ModifierFlags { .init(rawValue: flags) }

    var isValid: Bool {
        guard modifiers.isSubset(of: Self.supported) else { return false }
        if Self.functionKeys.contains(Int(keyCode)) { return true }
        guard !modifiers.isDisjoint(with: [.command, .control, .option]) else { return false }
        switch Int(keyCode) {
        case kVK_ANSI_A...kVK_Delete, kVK_Escape, kVK_ANSI_KeypadDecimal, kVK_ANSI_KeypadMultiply,
            kVK_ANSI_KeypadPlus, kVK_ANSI_KeypadClear, kVK_ANSI_KeypadDivide, kVK_ANSI_KeypadEnter,
            kVK_ANSI_KeypadMinus, kVK_ANSI_KeypadEquals...kVK_ANSI_Keypad8,
            kVK_ANSI_Keypad9...kVK_JIS_KeypadComma,
            kVK_Help, kVK_Home, kVK_PageUp, kVK_ForwardDelete, kVK_End, kVK_PageDown,
            kVK_LeftArrow...kVK_UpArrow:
            return true
        default:
            return false
        }
    }

    var isStandardCommand: Bool {
        guard modifiers == .command else { return false }
        // Global registrations survive layout changes. Protect the physical keys
        // and the current layout's equivalents for Settings, Close, Quit and Find.
        let reserved = [
            kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_X, kVK_ANSI_Z, kVK_ANSI_Q, kVK_Tab,
            kVK_ANSI_Comma, kVK_ANSI_W, kVK_ANSI_F,
        ]
        if reserved.contains(Int(keyCode)) { return true }
        guard let label = layoutLabel else { return false }
        return [",", "W", "Q", "F"].contains(label)
    }

    var carbonModifiers: UInt32 {
        var result = 0
        if modifiers.contains(.control) { result |= controlKey }
        if modifiers.contains(.option) { result |= optionKey }
        if modifiers.contains(.shift) { result |= shiftKey }
        if modifiers.contains(.command) { result |= cmdKey }
        return UInt32(result)
    }

    var displayString: String {
        var prefix = ""
        if modifiers.contains(.control) { prefix += "⌃" }
        if modifiers.contains(.option) { prefix += "⌥" }
        if modifiers.contains(.shift) { prefix += "⇧" }
        if modifiers.contains(.command) { prefix += "⌘" }
        return prefix + keyLabel
    }

    var menuEquivalent: String? {
        if Int(keyCode) == kVK_Space { return " " }
        guard let key = layoutLabel?.lowercased(), key.count == 1,
            key.first?.isLetter == true || key.first?.isNumber == true
        else { return nil }
        return key
    }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private static func synthesizesFunction(_ code: Int) -> Bool {
        functionKeys.contains(code)
            || [
                kVK_Home, kVK_End, kVK_PageDown, kVK_PageUp, kVK_ForwardDelete, kVK_Help,
                kVK_LeftArrow, kVK_RightArrow, kVK_DownArrow, kVK_UpArrow,
            ].contains(code)
    }

    func matchesSystemModifiers(_ bits: UInt32) -> Bool {
        let mask = Self.synthesizesFunction(Int(keyCode)) ? UInt32(kEventKeyModifierFnMask) : 0
        return bits & ~mask == carbonModifiers
    }

    private static let labels = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "⎋",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageDown: "⇟", kVK_PageUp: "⇞", kVK_Help: "Help", kVK_ANSI_KeypadEnter: "⌤",
        kVK_ANSI_KeypadClear: "Clear", kVK_LeftArrow: "←", kVK_RightArrow: "→",
        kVK_DownArrow: "↓", kVK_UpArrow: "↑",
    ]

    private var keyLabel: String {
        if let name = Self.labels[Int(keyCode)] { return name }
        if let index = Self.functionKeys.firstIndex(of: Int(keyCode)) { return "F\(index + 1)" }
        return layoutLabel ?? "Key \(keyCode)"
    }

    // Translate unmodified characters so ⌥V displays the key, not the symbol it types.
    private var layoutLabel: String? {
        guard
            let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
            let value = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(value).takeUnretainedValue()
        return withExtendedLifetime(data) {
            guard let bytes = CFDataGetBytePtr(data) else { return nil }
            let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
            var state: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 8)
            let status = UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, chars.count, &length, &chars
            )
            guard status == noErr, length > 0 else { return nil }
            return String(decoding: chars.prefix(length), as: UTF16.self).uppercased()
        }
    }
}
