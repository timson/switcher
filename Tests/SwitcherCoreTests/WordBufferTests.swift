import Testing
@testable import SwitcherCore

@Suite("WordBuffer")
struct WordBufferTests {
    @Test("Appends characters and commits on Space")
    func appendsCharactersAndCommitsOnSpace() {
        var buffer = WordBuffer()
        buffer.processKeyDown(keyCode: 4, modifiers: [], character: "h", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 14, modifiers: [], character: "e", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 37, modifiers: [], character: "l", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 37, modifiers: [], character: "l", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 31, modifiers: [], character: "o", activeLanguage: .english)

        #expect(buffer.currentWord == "hello")
        #expect(buffer.currentKeyCodes == [4, 14, 37, 37, 31])

        let result = buffer.processKeyDown(
            keyCode: WordBuffer.KeyCode.space,
            modifiers: [],
            character: " ",
            activeLanguage: .english
        )

        guard case .committed(let committed) = result else {
            Issue.record("Expected committed word on Space, got \(result)")
            return
        }
        #expect(committed.text == "hello")
        #expect(committed.keyCodes == [4, 14, 37, 37, 31])
        #expect(committed.reason == .space)
        #expect(committed.activeLanguage == .english)
        #expect(buffer.isEmpty)
    }

    @Test("Backspace removes last character and Option+Backspace clears all")
    func backspaceRemovesLastCharacterAndOptionBackspaceClearsAll() {
        var buffer = WordBuffer()
        buffer.processKeyDown(keyCode: 0, modifiers: [], character: "a", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 11, modifiers: [], character: "b", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 8, modifiers: [], character: "c", activeLanguage: .english)

        let back1 = buffer.processKeyDown(
            keyCode: WordBuffer.KeyCode.backspace,
            modifiers: [],
            character: "",
            activeLanguage: .english
        )
        #expect(back1 == .deletedLastCharacter)
        #expect(buffer.currentWord == "ab")

        let optBack = buffer.processKeyDown(
            keyCode: WordBuffer.KeyCode.backspace,
            modifiers: [.option],
            character: "",
            activeLanguage: .english
        )
        #expect(optBack == .discarded(.navigation))
        #expect(buffer.isEmpty)

        // Backspace on empty buffer is ignored cleanly.
        let backEmpty = buffer.processKeyDown(
            keyCode: WordBuffer.KeyCode.backspace,
            modifiers: [],
            character: "",
            activeLanguage: .english
        )
        #expect(backEmpty == .ignored)
    }

    @Test("Commits on Return, Keypad Enter, Tab, and Escape")
    func commitsOnReturnKeypadEnterTabAndEscape() {
        let boundaries: [(UInt16, WordBoundaryReason)] = [
            (WordBuffer.KeyCode.returnKey, .newline),
            (WordBuffer.KeyCode.keypadEnter, .newline),
            (WordBuffer.KeyCode.tab, .tab),
            (WordBuffer.KeyCode.escape, .escape)
        ]

        for (keyCode, expectedReason) in boundaries {
            var buffer = WordBuffer()
            buffer.processKeyDown(keyCode: 17, modifiers: [], character: "t", activeLanguage: .russian)
            let result = buffer.processKeyDown(
                keyCode: keyCode,
                modifiers: [],
                character: "",
                activeLanguage: .russian
            )
            guard case .committed(let word) = result else {
                Issue.record("Expected commit for keyCode \(keyCode)")
                return
            }
            #expect(word.reason == expectedReason)
            #expect(word.text == "t")
            #expect(buffer.isEmpty)
        }
    }

    @Test("Navigation keys and Command/Control shortcuts discard buffer")
    func navigationKeysAndShortcutsDiscardBuffer() {
        var buffer = WordBuffer()
        buffer.processKeyDown(keyCode: 0, modifiers: [], character: "a", activeLanguage: .english)
        let arrowResult = buffer.processKeyDown(
            keyCode: WordBuffer.KeyCode.leftArrow,
            modifiers: [],
            character: "",
            activeLanguage: .english
        )
        #expect(arrowResult == .discarded(.navigation))
        #expect(buffer.isEmpty)

        buffer.processKeyDown(keyCode: 0, modifiers: [], character: "a", activeLanguage: .english)
        let cmdResult = buffer.processKeyDown(
            keyCode: 8,
            modifiers: [.command],
            character: "c",
            activeLanguage: .english
        )
        #expect(cmdResult == .discarded(.shortcut))
        #expect(buffer.isEmpty)
    }

    @Test("Buffers punctuation keys used as Russian and Hebrew letters")
    func buffersPunctuationKeysUsedAsRussianAndHebrewLetters() {
        var buffer = WordBuffer()
        // In Hebrew Standard: ',' -> 'ת', '.' -> 'ץ', ';' -> 'ף'
        buffer.processKeyDown(keyCode: 43, modifiers: [], character: "ת", activeLanguage: .hebrew)
        buffer.processKeyDown(keyCode: 47, modifiers: [], character: "ץ", activeLanguage: .hebrew)
        buffer.processKeyDown(keyCode: 41, modifiers: [], character: "ף", activeLanguage: .hebrew)

        #expect(buffer.currentWord == "תץף")
        #expect(buffer.currentKeyCodes == [43, 47, 41])
    }

    @Test("Universal punctuation commits word without breaking RU/HE letter keys")
    func universalPunctuationCommitsWord() {
        var buffer = WordBuffer()
        buffer.processKeyDown(keyCode: 5, modifiers: [], character: "g", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 4, modifiers: [], character: "h", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 11, modifiers: [], character: "b", activeLanguage: .english)

        // '!' is never a letter in EN, RU, or HE -> commits immediately.
        let result = buffer.processKeyDown(keyCode: 18, modifiers: [.shift], character: "!", activeLanguage: .english)
        guard case .committed(let word) = result else {
            Issue.record("Expected commit on '!', got \(result)")
            return
        }
        #expect(word.reason == .punctuation)
        #expect(word.text == "ghb")
        #expect(buffer.isEmpty)
    }

    @Test("Explicit resets and max length cap")
    func explicitResetsAndMaxLengthCap() {
        var buffer = WordBuffer(maxLength: 3)
        buffer.processKeyDown(keyCode: 0, modifiers: [], character: "a", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 1, modifiers: [], character: "s", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 2, modifiers: [], character: "d", activeLanguage: .english)
        buffer.processKeyDown(keyCode: 3, modifiers: [], character: "f", activeLanguage: .english)

        #expect(buffer.currentWord == "sdf")

        let resetResult = buffer.reset(reason: .secureInput)
        #expect(resetResult == .discarded(.secureInput))
        #expect(buffer.isEmpty)
    }
}
