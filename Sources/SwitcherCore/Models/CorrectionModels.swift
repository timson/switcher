import Foundation

/// Configurable hotkey presets for manually converting the last typed word (Phase 3).
public enum ConvertLastWordHotkeyPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case commandShiftZ = "command_shift_z"
    case singleRightOption = "single_right_option"
    case singleLeftOption = "single_left_option"
    case optionShiftSpace = "option_shift_space"
    case pauseBreakF15 = "pause_break_f15"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .commandShiftZ: return "Command + Shift + Z (⌘ ⇧ Z)"
        case .singleRightOption: return "Single-Tap Right Option (Right ⌥)"
        case .singleLeftOption: return "Single-Tap Left Option (Left ⌥)"
        case .optionShiftSpace: return "Option + Shift + Space (⌥ ⇧ Space)"
        case .pauseBreakF15: return "Pause / Break (F15)"
        case .disabled: return "Disabled"
        }
    }

    public var shortLabel: String {
        switch self {
        case .commandShiftZ: return "⌘ ⇧ Z"
        case .singleRightOption: return "Right ⌥"
        case .singleLeftOption: return "Left ⌥"
        case .optionShiftSpace: return "⌥ ⇧ Space"
        case .pauseBreakF15: return "F15"
        case .disabled: return "Off"
        }
    }

    public func matchesKeyDown(keyCode: UInt16, modifiers: KeyModifierFlags) -> Bool {
        let relevant = modifiers.intersection([.shift, .control, .option, .command])
        switch self {
        case .commandShiftZ:
            return keyCode == 6 && relevant == [.command, .shift]
        case .optionShiftSpace:
            return keyCode == 49 && relevant == [.option, .shift]
        case .pauseBreakF15:
            return keyCode == 113 && relevant.isEmpty
        case .singleRightOption, .singleLeftOption, .disabled:
            return false
        }
    }
}

/// Configurable hotkey presets for undoing the last automatic correction (Phase 3).
public enum UndoAutoSwitchHotkeyPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case controlOptionZ = "control_option_z"
    case commandOptionZ = "command_option_z"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .controlOptionZ: return "Control + Option + Z (⌃ ⌥ Z)"
        case .commandOptionZ: return "Command + Option + Z (⌘ ⌥ Z)"
        case .disabled: return "Disabled"
        }
    }

    public var shortLabel: String {
        switch self {
        case .controlOptionZ: return "⌃ ⌥ Z"
        case .commandOptionZ: return "⌘ ⌥ Z"
        case .disabled: return "Off"
        }
    }

    public func matchesKeyDown(keyCode: UInt16, modifiers: KeyModifierFlags) -> Bool {
        let relevant = modifiers.intersection([.shift, .control, .option, .command])
        switch self {
        case .controlOptionZ:
            return keyCode == 6 && relevant == [.control, .option]
        case .commandOptionZ:
            return keyCode == 6 && relevant == [.command, .option]
        case .disabled:
            return false
        }
    }
}

/// Strategy used by `RetroactiveCorrector` to type converted text after erasing the mistyped word.
public enum TextInjectionMethod: String, CaseIterable, Codable, Identifiable, Sendable {
    case unicodeEvents = "unicode_events"
    case clipboardPaste = "clipboard_paste"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unicodeEvents: return "Direct Unicode Events (Recommended)"
        case .clipboardPaste: return "Clipboard-Preserving Paste (Fallback)"
        }
    }
}

/// Captures the boundary keystroke that terminated a word so `RetroactiveCorrector`
/// can swallow it, fix the word, and faithfully replay it afterward (preventing premature
/// sends on Return in chat apps and avoiding race conditions on Space/punctuation).
public struct BoundaryKeystroke: Equatable, Sendable {
    public let keyCode: UInt16
    public let modifiers: KeyModifierFlags
    public let character: String
    public let reason: WordBoundaryReason

    public init(
        keyCode: UInt16,
        modifiers: KeyModifierFlags,
        character: String,
        reason: WordBoundaryReason
    ) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.character = character
        self.reason = reason
    }

    /// Number of visible characters this boundary inserts into a text field when not swallowed.
    public var insertedCharacterCount: Int {
        switch reason {
        case .space, .tab, .punctuation:
            return 1
        case .newline, .escape, .navigation, .mouseClick, .shortcut, .appSwitch, .layoutSwitch, .secureInput, .paused, .manualReset:
            return 0
        }
    }
}

/// Snapshot of a retroactive conversion so it can be undone cleanly or cycled to a third language.
public struct LastCorrectionRecord: Equatable, Sendable {
    public let originalEntries: [KeystrokeEntry]
    public let originalText: String
    public let originalLanguage: SupportedLanguage
    public let convertedText: String
    public let targetLanguage: SupportedLanguage
    public let trailingBoundary: BoundaryKeystroke?
    public let wasAutomatic: Bool
    public let timestamp: Date

    public init(
        originalEntries: [KeystrokeEntry],
        originalText: String,
        originalLanguage: SupportedLanguage,
        convertedText: String,
        targetLanguage: SupportedLanguage,
        trailingBoundary: BoundaryKeystroke?,
        wasAutomatic: Bool,
        timestamp: Date = Date()
    ) {
        self.originalEntries = originalEntries
        self.originalText = originalText
        self.originalLanguage = originalLanguage
        self.convertedText = convertedText
        self.targetLanguage = targetLanguage
        self.trailingBoundary = trailingBoundary
        self.wasAutomatic = wasAutomatic
        self.timestamp = timestamp
    }

    /// Total characters currently in the text field representing this converted word (+ trailing space/punct).
    public var replaceableCharacterCount: Int {
        convertedText.count + (trailingBoundary?.insertedCharacterCount ?? 0)
    }
}
