import AppKit
import Carbon

extension CGEvent {
    /// Check the event payload before any text is removed. This cannot verify
    /// whether the destination editor will accept the event after posting.
    func setVerifiedKeyboardText(_ text: String) -> Bool {
        let units = Array(text.utf16)
        keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        var readback = [UniChar](repeating: 0, count: units.count)
        var length = 0
        keyboardGetUnicodeString(maxStringLength: readback.count, actualStringLength: &length, unicodeString: &readback)
        return length == units.count && readback == units
    }
}

/// Compatibility for a terminal or web editor which doesn't implement writable
/// Accessibility ranges. Only the freshly typed word is eligible, never a
/// previous word, a delayed operation, a user selection or an undo.
enum InlineWordEdit {
    enum Field {
        case opaque
        case editable
        case blocked
    }

    static let supportedApps: Set<String> = ["dev.herdr.app", "com.openai.codex", "org.mozilla.firefox"]

    static func accepts(
        app: String, field: Field, word: CommittedWord, replacement: String, boundary: BoundaryKeystroke
    ) -> Bool {
        guard supportedApps.contains(app), field != .blocked,
              field != .opaque || app != "org.mozilla.firefox",
              boundary.reason == .space, boundary.keyCode == WordBuffer.KeyCode.space,
              boundary.modifiers.isDisjoint(with: [.shift, .command, .control, .option]),
              word.reason == .space, (1...48).contains(word.entries.count),
              word.entries.count == replacement.count, !replacement.contains(where: { $0.isWhitespace }),
              let last = word.entries.last, (0...2).contains(word.timestamp.timeIntervalSince(last.timestamp))
        else { return false }
        // No dead keys, IME compositions, multi-unit graphemes or control characters.
        return zip(word.entries, replacement).allSatisfy { entry, character in
            entry.keyCode < WordBuffer.KeyCode.tab && entry.keyCode != WordBuffer.KeyCode.returnKey
                && entry.modifiers.isDisjoint(with: [.command, .control, .option])
                && entry.character.utf16.count == 1 && character.utf16.count == 1
                && entry.character.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
                && character.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
        }
    }

    /// Construct the entire batch before changing layouts or sending any key.
    static func events(
        app: String, word: CommittedWord, replacement: String, heldKeys: Set<CGKeyCode>
    ) -> [CGEvent]? {
        guard !replacement.isEmpty, word.entries.count == replacement.count,
              let source = CGEventSource(stateID: .privateState) else { return nil }
        // Never send a second down/up pair for a physical key still held at
        // Space. A host may drop the duplicate down or treat it as a repeat.
        let carrier = [kVK_ANSI_A, kVK_ANSI_S, kVK_ANSI_D, kVK_ANSI_F, kVK_ANSI_J, kVK_ANSI_K]
            .map { CGKeyCode($0) }.first { !heldKeys.contains($0) }
        var events: [CGEvent] = []
        func add(_ code: CGKeyCode, _ text: String? = nil, shifted: Bool = false) -> Bool {
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return false }
                event.flags = shifted ? .maskShift : []
                event.setIntegerValueField(.eventSourceUserData, value: RetroactiveCorrector.syntheticEventMagicTag)
                if let text, !event.setVerifiedKeyboardText(text) { return false }
                events.append(event)
            }
            return true
        }
        for _ in word.entries {
            guard add(WordBuffer.KeyCode.backspace) else { return nil }
        }
        if app == "dev.herdr.app" {
            // Herdr accepts a whole Unicode string in one keyDown. Keep the final
            // letter in that payload even when its physical key is still held at Space.
            // Leave Space to the original event. No clipboard, timers or delayed keys.
            guard let carrier, add(carrier, replacement) else { return nil }
            return events
        }
        for (entry, character) in zip(word.entries, replacement) {
            let shifted = character.isLetter ? character.isUppercase : entry.modifiers.contains(.shift)
            let code = heldKeys.contains(entry.keyCode) ? carrier : entry.keyCode
            guard let code, add(code, String(character), shifted: shifted) else { return nil }
        }
        return events
    }
}
