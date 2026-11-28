import Foundation

/// Configurable global hotkey options for manually cycling keyboard layouts.
public enum CycleHotkeyPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case optionSpace = "option_space"
    case doubleTapShift = "double_tap_shift"
    case controlSpace = "control_space"
    case commandShiftSpace = "command_shift_space"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .optionSpace: return "Option + Space (⌥ Space)"
        case .doubleTapShift: return "Double-Tap Shift (⇧ ⇧)"
        case .controlSpace: return "Control + Space (⌃ Space)"
        case .commandShiftSpace: return "Command + Shift + Space (⌘ ⇧ Space)"
        case .disabled: return "Disabled"
        }
    }

    public var shortLabel: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .doubleTapShift: return "⇧ ⇧"
        case .controlSpace: return "⌃ Space"
        case .commandShiftSpace: return "⌘ ⇧ Space"
        case .disabled: return "Off"
        }
    }

    /// Evaluates whether a `keyDown` event matches this combo hotkey.
    /// Double-tap Shift is evaluated separately via `DoubleTapShiftDetector`.
    public func matchesKeyDown(keyCode: UInt16, modifiers: KeyModifierFlags) -> Bool {
        // kVK_Space == 49 (0x31)
        let spaceKeyCode: UInt16 = 49
        let relevant = modifiers.intersection([.shift, .control, .option, .command])

        switch self {
        case .optionSpace:
            return keyCode == spaceKeyCode && relevant == [.option]
        case .controlSpace:
            return keyCode == spaceKeyCode && relevant == [.control]
        case .commandShiftSpace:
            return keyCode == spaceKeyCode && relevant == [.command, .shift]
        case .doubleTapShift, .disabled:
            return false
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
