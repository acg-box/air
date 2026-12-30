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
        // Carbon receives global shortcuts before the panel or its field editor.
        // Protect both the saved physical keys and their current layout equivalents.
        func matches(_ codes: [Int], _ labels: [String]) -> Bool {
            if codes.contains(Int(keyCode)) { return true }
            guard let label = layoutLabel else { return false }
            return labels.contains(label)
        }
        let navigation = modifiers.subtracting(.shift)
        if navigation == .command || navigation == .option,
            [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow].contains(Int(keyCode))
        {
            return true
        }
        if modifiers == .option {
            return [kVK_Return, kVK_Delete, kVK_ForwardDelete].contains(Int(keyCode))
        }
        if navigation == .control {
            if matches([kVK_ANSI_A, kVK_ANSI_E], ["A", "E"]) { return true }
            return modifiers == .control && matches([kVK_ANSI_K, kVK_ANSI_N, kVK_ANSI_P], ["K", "N", "P"])
        }
        if modifiers == [.command, .shift] { return matches([kVK_ANSI_Z], ["Z"]) }
        guard modifiers == .command else { return false }
        return matches(
            [
                kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_X, kVK_ANSI_Z, kVK_ANSI_Q, kVK_Tab,
                kVK_ANSI_Comma, kVK_ANSI_W, kVK_ANSI_F, kVK_ANSI_H, kVK_ANSI_N, kVK_ANSI_P, kVK_ANSI_R,
                kVK_Return, kVK_Delete, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
                kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4, kVK_ANSI_Keypad5,
                kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9,
            ],
            [
                "A", "C", "V", "X", "Z", "Q", ",", "W", "F", "H", "N", "P", "R",
                "1", "2", "3", "4", "5", "6", "7", "8", "9",
            ])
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

    @MainActor static var pasteKeyCode: UInt16? {
        pasteKeyCode(in: TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue())
    }

    // Dvorak and Dvorak–QWERTY ⌘ use different keys for Paste. Check the Command layer
    // at delivery time and leave the copy for manual paste if the layout has no ⌘V.
    static func pasteKeyCode(in source: TISInputSource?) -> UInt16? {
        guard let layout = KeyboardLayout(source) else { return nil }
        return (UInt16(0)...127).first { layout.label($0, command: true) == "V" }
    }

    // Translate unmodified characters so ⌥V displays the key, not the symbol it types.
    private var layoutLabel: String? {
        let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()
        return KeyboardLayout(source)?.label(keyCode)
    }

    private struct KeyboardLayout {
        let data: CFData
        let keyboardType = UInt32(LMGetKbdType())

        init?(_ source: TISInputSource?) {
            guard let source, let value = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
            else { return nil }
            data = Unmanaged<CFData>.fromOpaque(value).takeUnretainedValue()
        }

        func label(_ keyCode: UInt16, command: Bool = false) -> String? {
            withExtendedLifetime(data) {
                guard let bytes = CFDataGetBytePtr(data) else { return nil }
                let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
                let action = command ? kUCKeyActionDown : kUCKeyActionDisplay
                let modifiers = command ? UInt32(cmdKey >> 8) : 0
                var state: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 8)
                let status = UCKeyTranslate(
                    layout, keyCode, UInt16(action), modifiers, keyboardType,
                    OptionBits(kUCKeyTranslateNoDeadKeysMask), &state, chars.count, &length, &chars
                )
                guard status == noErr, length > 0 else { return nil }
                return String(decoding: chars.prefix(length), as: UTF16.self).uppercased()
            }
        }
    }
}
