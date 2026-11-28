import Foundation

/// A single captured physical keystroke stored in the ephemeral in-memory word buffer.
public struct KeystrokeEntry: Equatable, Sendable {
    /// Physical ANSI hardware keycode (`kVK_*`).
    public let keyCode: UInt16
    /// Active modifier flags at key-down time.
    public let modifiers: KeyModifierFlags
    /// Unicode character produced by the active macOS layout (empty if non-printing).
    public let character: String
    /// Capture timestamp.
    public let timestamp: Date

    public init(
        keyCode: UInt16,
        modifiers: KeyModifierFlags,
        character: String,
        timestamp: Date = Date()
    ) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.character = character
        self.timestamp = timestamp
    }
}

/// Reason a buffered word was committed or discarded.
public enum WordBoundaryReason: String, Equatable, Sendable {
    case space
    case newline
    case tab
    case punctuation
    case escape
    case navigation
    case mouseClick
    case shortcut
    case appSwitch
    case layoutSwitch
    case secureInput
    case paused
    case manualReset

    /// Whether this boundary represents natural word completion eligible for auto-detection.
    public var triggersAutoDetection: Bool {
        switch self {
        case .space, .newline, .tab, .punctuation:
            return true
        case .escape, .navigation, .mouseClick, .shortcut, .appSwitch, .layoutSwitch, .secureInput, .paused, .manualReset:
            return false
        }
    }
}

/// Immutable snapshot of a completed word emitted when a word boundary occurs.
/// Used for Phase 1 internal diagnostics and as the input hook for Phase 2 detection.
public struct CommittedWord: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let entries: [KeystrokeEntry]
    public let reason: WordBoundaryReason
    public let activeLanguage: SupportedLanguage?
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        entries: [KeystrokeEntry],
        reason: WordBoundaryReason,
        activeLanguage: SupportedLanguage?,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.entries = entries
        self.reason = reason
        self.activeLanguage = activeLanguage
        self.timestamp = timestamp
    }

    /// Concatenated text as typed in the active layout.
    public var text: String {
        entries.map(\.character).joined()
    }

    /// Sequence of hardware keycodes for multi-layout projection (Phase 2/3).
    public var keyCodes: [UInt16] {
        entries.map(\.keyCode)
    }
}
