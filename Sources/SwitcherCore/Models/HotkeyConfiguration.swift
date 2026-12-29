import Foundation

/// Configurable global hotkey options for manually cycling keyboard layouts.
public enum CycleHotkeyPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case optionSpace = "option_space"
    case doubleTapShift = "double_tap_shift"
    case controlShift = "control_shift"
    case commandShift = "command_shift"
    case optionShift = "option_shift"
    case controlSpace = "control_space"
    case commandShiftSpace = "command_shift_space"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .optionSpace: return "Option + Space (⌥ Space)"
        case .doubleTapShift: return "Double-Tap Shift (⇧ ⇧)"
        case .controlShift: return "Control + Shift (⌃ ⇧)"
        case .commandShift: return "Command + Shift (⌘ ⇧)"
        case .optionShift: return "Option + Shift (⌥ ⇧)"
        case .controlSpace: return "Control + Space (⌃ Space)"
        case .commandShiftSpace: return "Command + Shift + Space (⌘ ⇧ Space)"
        case .disabled: return "Disabled"
        }
    }

    public var shortLabel: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .doubleTapShift: return "⇧ ⇧"
        case .controlShift: return "⌃ ⇧"
        case .commandShift: return "⌘ ⇧"
        case .optionShift: return "⌥ ⇧"
        case .controlSpace: return "⌃ Space"
        case .commandShiftSpace: return "⌘ ⇧ Space"
        case .disabled: return "Off"
        }
    }

    /// Evaluates whether a `keyDown` event matches this combo hotkey.
    /// Modifier-only presets (`doubleTapShift`, `controlShift`, `commandShift`, `optionShift`)
    /// are evaluated via `DoubleTapShiftDetector` / `ModifierTriggerDetector`.
    public func matchesKeyDown(keyCode: UInt16, modifiers: KeyModifierFlags) -> Bool {
        let spaceKeyCode: UInt16 = 49
        let relevant = modifiers.intersection([.shift, .control, .option, .command])

        switch self {
        case .optionSpace:
            return keyCode == spaceKeyCode && relevant == [.option]
        case .controlSpace:
            return keyCode == spaceKeyCode && relevant == [.control]
        case .commandShiftSpace:
            return keyCode == spaceKeyCode && relevant == [.command, .shift]
        case .doubleTapShift, .controlShift, .commandShift, .optionShift, .disabled:
            return false
        }
    }

    /// Required modifier pair if this preset is a modifier-only chord (e.g., `⌃ + ⇧`).
    public var modifierOnlyChord: KeyModifierFlags? {
        switch self {
        case .controlShift: return [.control, .shift]
        case .commandShift: return [.command, .shift]
        case .optionShift: return [.option, .shift]
        default: return nil
        }
    }
}

/// Optional direct left/right modifier keys to switch straight to English vs. secondary language
/// without cycling (e.g. Left ⌘ = Always EN, Right ⌘ = Always RU).
public enum DirectLanguageHotkeyPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case disabled = "disabled"
    case leftRightCommand = "left_right_command"
    case leftRightOption = "left_right_option"
    case leftRightShift = "left_right_shift"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .disabled: return "Disabled"
        case .leftRightCommand: return "Left ⌘ = EN, Right ⌘ = Secondary"
        case .leftRightOption: return "Left ⌥ = EN, Right ⌥ = Secondary"
        case .leftRightShift: return "Left ⇧ = EN, Right ⇧ = Secondary"
        }
    }
}

/// Platform-neutral modifier bitmask for testing and event storage.
public struct KeyModifierFlags: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let shift    = KeyModifierFlags(rawValue: 1 << 0)
    public static let control  = KeyModifierFlags(rawValue: 1 << 1)
    public static let option   = KeyModifierFlags(rawValue: 1 << 2)
    public static let command  = KeyModifierFlags(rawValue: 1 << 3)
    public static let capsLock = KeyModifierFlags(rawValue: 1 << 4)
}

/// User-recorded arbitrary global keyboard shortcut (`keyCode` + modifier mask).
public struct CustomShortcut: Codable, Equatable, Hashable, Sendable {
    public let keyCode: UInt16
    public let modifiers: KeyModifierFlags

    public init(keyCode: UInt16, modifiers: KeyModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection([.shift, .control, .option, .command])
    }

    public func matchesKeyDown(keyCode: UInt16, modifiers: KeyModifierFlags) -> Bool {
        let relevant = modifiers.intersection([.shift, .control, .option, .command])
        return self.keyCode == keyCode && self.modifiers == relevant
    }

    /// True if this shortcut is safe as a global hotkey (either F1–F20, or includes Cmd/Ctrl/Opt).
    public var isValidGlobalHotkey: Bool {
        if Self.functionKeyNames[keyCode] != nil {
            return true
        }
        return !modifiers.intersection([.command, .control, .option]).isEmpty
    }

    /// Human-readable macOS shortcut label (e.g., `⌃ ⌥ Space`, `⌘ ⇧ K`, `F15`).
    public var displayLabel: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("⌃") }
        if modifiers.contains(.option) { parts.append("⌥") }
        if modifiers.contains(.shift) { parts.append("⇧") }
        if modifiers.contains(.command) { parts.append("⌘") }
        parts.append(Self.keyName(for: keyCode))
        return parts.joined(separator: " ")
    }

    public static func keyName(for keyCode: UInt16) -> String {
        if let fn = functionKeyNames[keyCode] { return fn }
        if let special = specialKeyNames[keyCode] { return special }
        if let ansi = ansiKeyNames[keyCode] { return ansi }
        return "Key(\(keyCode))"
    }

    private static let functionKeyNames: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13",
        107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"
    ]

    private static let specialKeyNames: [UInt16: String] = [
        49: "Space", 48: "Tab", 36: "Return", 76: "Enter", 51: "Delete",
        53: "Esc", 117: "FwdDel", 123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "Home", 119: "End", 116: "PgUp", 121: "PgDn"
    ]

    private static let ansiKeyNames: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[",
        34: "I", 35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\",
        43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 50: "`"
    ]
}

/// Screen anchor position for the optional floating Micro-HUD pill.
public enum MicroHUDPosition: String, CaseIterable, Codable, Identifiable, Sendable {
    case atTextCaret = "at_text_caret"
    case topCenter = "top_center"
    case bottomCenter = "bottom_center"
    case nearCursor = "near_cursor"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .atTextCaret: return "At Text Caret (Fallback: Top Center)"
        case .topCenter: return "Top Center (Below Menu Bar)"
        case .bottomCenter: return "Bottom Center (Above Dock / Console)"
        case .nearCursor: return "Near Mouse Cursor"
        }
    }
}
