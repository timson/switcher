import Foundation

/// Outcome of feeding a `keyDown` event into `WordBuffer`.
public enum BufferEventResult: Equatable, Sendable {
    case appended(KeystrokeEntry)
    case deletedLastCharacter
    case committed(CommittedWord)
    case discarded(WordBoundaryReason)
    case ignored
}

/// Ephemeral in-memory word buffer tracking the current typed word as hardware keycodes
/// and produced characters. Never persists any data to disk.
public struct WordBuffer: Sendable {
    public static let defaultMaxLength = 128

    /// Hardware ANSI keycodes used for boundary/navigation detection.
    public enum KeyCode {
        public static let returnKey: UInt16 = 36       // kVK_Return
        public static let tab: UInt16 = 48             // kVK_Tab
        public static let space: UInt16 = 49           // kVK_Space
        public static let backspace: UInt16 = 51       // kVK_Delete
        public static let escape: UInt16 = 53          // kVK_Escape
        public static let keypadEnter: UInt16 = 76     // kVK_ANSI_KeypadEnter
        public static let home: UInt16 = 115           // kVK_Home
        public static let pageUp: UInt16 = 116         // kVK_PageUp
        public static let forwardDelete: UInt16 = 117  // kVK_ForwardDelete
        public static let end: UInt16 = 119            // kVK_End
        public static let pageDown: UInt16 = 121       // kVK_PageDown
        public static let leftArrow: UInt16 = 123      // kVK_LeftArrow
        public static let rightArrow: UInt16 = 124     // kVK_RightArrow
        public static let downArrow: UInt16 = 125      // kVK_DownArrow
        public static let upArrow: UInt16 = 126        // kVK_UpArrow

        /// Modifier-only virtual keycodes (Command, Shift, CapsLock, Option, Control, Fn).
        public static let modifierKeyCodes: Set<UInt16> = [
            54, 55, 56, 57, 58, 59, 60, 61, 62, 63
        ]

        /// Function keys F1–F20.
        public static let functionKeyCodes: Set<UInt16> = [
            122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
            103, 111, 105, 107, 113, 106, 64, 79, 80, 90
        ]

        /// Navigation / cursor-moving keycodes.
        public static let navigationKeyCodes: Set<UInt16> = [
            home, pageUp, forwardDelete, end, pageDown,
            leftArrow, rightArrow, downArrow, upArrow
        ]
    }

    public private(set) var entries: [KeystrokeEntry] = []
    public let maxLength: Int

    public init(maxLength: Int = WordBuffer.defaultMaxLength) {
        self.maxLength = max(1, maxLength)
    }

    /// Concatenated text of the currently buffered word.
    public var currentWord: String {
        entries.map(\.character).joined()
    }

    /// Sequence of raw hardware keycodes currently in the buffer.
    public var currentKeyCodes: [UInt16] {
        entries.map(\.keyCode)
    }

    public var isEmpty: Bool {
        entries.isEmpty
    }

    public var count: Int {
        entries.count
    }

    /// Processes a single `keyDown` event and updates the buffer state.
    ///
    /// Note: Punctuation keys like `,`, `.`, `;`, `'`, `[`, `]` are intentionally buffered
    /// because they map to letters in Russian (`б`, `ю`, `ж`, `э`, `х`, `ъ`) and Hebrew (`ת`, `ץ`, `ף`).
    @discardableResult
    public mutating func processKeyDown(
        keyCode: UInt16,
        modifiers: KeyModifierFlags,
        character: String,
        activeLanguage: SupportedLanguage?,
        timestamp: Date = Date()
    ) -> BufferEventResult {
        // Ignore modifier-only or function keys without disturbing the buffer.
        if KeyCode.modifierKeyCodes.contains(keyCode) || KeyCode.functionKeyCodes.contains(keyCode) {
            return .ignored
        }

        // Any Command or Control chord (e.g. Cmd+C, Cmd+V, Ctrl+A) resets the buffer.
        if modifiers.contains(.command) || modifiers.contains(.control) {
            return discard(reason: .shortcut)
        }

        // Handle Backspace (Delete).
        if keyCode == KeyCode.backspace {
            // Option+Backspace deletes a whole word; clear buffer to stay synchronized.
            if modifiers.contains(.option) {
                return discard(reason: .navigation)
            }
            if !entries.isEmpty {
                entries.removeLast()
                return .deletedLastCharacter
            }
            return .ignored
        }

        // Word-committing boundaries (Space, Return, Enter, Tab, Escape).
        if let boundaryReason = commitBoundaryReason(for: keyCode) {
            // A modified boundary may be an app command. Replaying Shift+Return
            // as Return, for example, can send a message instead of adding a line.
            if !modifiers.isDisjoint(with: [.shift, .option]) {
                return discard(reason: .shortcut)
            }
            return commitIfNonEmpty(
                reason: boundaryReason,
                activeLanguage: activeLanguage,
                timestamp: timestamp
            )
        }

        // Cursor navigation keys invalidate our knowledge of the current word.
        if KeyCode.navigationKeyCodes.contains(keyCode) {
            return discard(reason: .navigation)
        }

        // Universal punctuation boundaries (characters that are never letters in EN, RU, or HE).
        // Note: ',', '.', ';', '\'', '[', ']', '/', '=' are NOT here because they produce
        // Russian or Hebrew letters on standard/phonetic layouts.
        if isUniversalPunctuationBoundary(character: character) {
            return commitIfNonEmpty(
                reason: .punctuation,
                activeLanguage: activeLanguage,
                timestamp: timestamp
            )
        }

        // Only buffer printable characters (skip empty strings or ASCII control characters).
        guard !character.isEmpty, isPrintable(character) else {
            return .ignored
        }

        let entry = KeystrokeEntry(
            keyCode: keyCode,
            modifiers: modifiers,
            character: character,
            timestamp: timestamp
        )
        if entries.count >= maxLength {
            entries.removeFirst()
        }
        entries.append(entry)
        return .appended(entry)
    }

    /// Explicitly clears the buffer (e.g., on mouse click, app focus change, secure input, or pause).
    @discardableResult
    public mutating func reset(reason: WordBoundaryReason) -> BufferEventResult {
        discard(reason: reason)
    }

    private func commitBoundaryReason(for keyCode: UInt16) -> WordBoundaryReason? {
        switch keyCode {
        case KeyCode.space:
            return .space
        case KeyCode.returnKey, KeyCode.keypadEnter:
            return .newline
        case KeyCode.tab:
            return .tab
        case KeyCode.escape:
            return .escape
        default:
            return nil
        }
    }

    private mutating func commitIfNonEmpty(
        reason: WordBoundaryReason,
        activeLanguage: SupportedLanguage?,
        timestamp: Date
    ) -> BufferEventResult {
        guard !entries.isEmpty else {
            return .ignored
        }
        let snapshot = CommittedWord(
            entries: entries,
            reason: reason,
            activeLanguage: activeLanguage,
            timestamp: timestamp
        )
        entries.removeAll(keepingCapacity: true)
        return .committed(snapshot)
    }

    private mutating func discard(reason: WordBoundaryReason) -> BufferEventResult {
        guard !entries.isEmpty else {
            return .ignored
        }
        entries.removeAll(keepingCapacity: true)
        return .discarded(reason)
    }

    private func isPrintable(_ string: String) -> Bool {
        for scalar in string.unicodeScalars {
            // Reject C0 control chars (< 0x20) and DEL (0x7F).
            if scalar.value < 0x20 || scalar.value == 0x7F {
                return false
            }
        }
        return true
    }

    private func isUniversalPunctuationBoundary(character: String) -> Bool {
        guard character.count == 1, let ch = character.first else { return false }
        return Self.universalBoundaryPunctuation.contains(ch)
    }

    /// Characters that act strictly as punctuation across EN, RU (Standard & Phonetic), and HE.
    private static let universalBoundaryPunctuation: Set<Character> = [
        "!", "?", "(", ")", ":", "\"", "«", "»", "—", "–"
    ]
}
