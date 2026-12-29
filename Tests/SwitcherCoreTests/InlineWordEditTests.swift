import CoreGraphics
import Foundation
import Testing
@testable import SwitcherCore

@Suite("Space correction in terminal and browser fields")
struct InlineWordEditTests {
    private let space = BoundaryKeystroke(keyCode: 49, modifiers: [], character: " ", reason: .space)
    private func fixture(
        text: String = "ghbdtn", codes: [UInt16] = [5, 4, 11, 2, 17, 45],
        modifiers: KeyModifierFlags = [], age: TimeInterval = 0
    ) -> CommittedWord {
        let now = Date()
        let entries = zip(text, codes).map {
            KeystrokeEntry(keyCode: $1, modifiers: modifiers, character: String($0), timestamp: now.addingTimeInterval(-age))
        }
        return CommittedWord(entries: entries, reason: .space, activeLanguage: .english, timestamp: now)
    }

    @Test("An unknown caret is only accepted for the two known opaque apps")
    func policy() {
        for app in ["dev.herdr.app", "com.openai.codex", "org.mozilla.firefox", "com.apple.Passwords", "other"] {
            let knownOpaque = app == "dev.herdr.app" || app == "com.openai.codex"
            let word = fixture()
            #expect(InlineWordEdit.accepts(app: app, field: .opaque, word: word, replacement: "привет", boundary: space) == knownOpaque)
            #expect(InlineWordEdit.accepts(app: app, field: .editable, word: word, replacement: "привет", boundary: space)
                    == (knownOpaque || app == "org.mozilla.firefox"))
            #expect(!InlineWordEdit.accepts(app: app, field: .blocked, word: word, replacement: "привет", boundary: space))
        }
    }

    @Test("Stale, modified, compound or non-literal input cannot generate a keyboard edit")
    func guards() {
        func eligible(_ word: CommittedWord, _ text: String, _ boundary: BoundaryKeystroke) -> Bool {
            InlineWordEdit.accepts(app: "dev.herdr.app", field: .opaque, word: word, replacement: text, boundary: boundary)
        }
        #expect(!eligible(fixture(age: 3), "привет", space))
        #expect(!eligible(fixture(modifiers: .option), "привет", space))
        #expect(!eligible(fixture(), "не привет", space))
        #expect(!eligible(fixture(), "приве\n", space))
        #expect(!eligible(fixture(text: "a", codes: [36]), "ф", space))
        #expect(!eligible(fixture(text: "a", codes: [48]), "ф", space))
        for key in [
            BoundaryKeystroke(keyCode: 36, modifiers: [], character: "\r", reason: .newline),
            BoundaryKeystroke(keyCode: 48, modifiers: [], character: "\t", reason: .tab),
            BoundaryKeystroke(keyCode: 49, modifiers: .shift, character: " ", reason: .space)
        ] {
            #expect(!eligible(fixture(), "привет", key))
        }
    }

    @Test("Both directions use tagged, paired events in order without replaying the space")
    func delivery() throws {
        for (word, replacement) in [(fixture(), "привет"), (fixture(text: "руддщ", codes: [4,14,37,37,31]), "hello")] {
            let events = try #require(InlineWordEdit.events(app: "org.mozilla.firefox", word: word,
                                                           replacement: replacement, heldKeys: []))
            let codes = Array(repeating: UInt16(51), count: word.entries.count) + word.keyCodes
            #expect(events.count == codes.count * 2)
            var inserted = ""
            for (i,event) in events.enumerated() {
                #expect(event.type == (i.isMultiple(of: 2) ? .keyDown : .keyUp))
                #expect(event.getIntegerValueField(.eventSourceUserData) == RetroactiveCorrector.syntheticEventMagicTag)
                #expect(event.getIntegerValueField(.keyboardEventKeycode) == Int64(codes[i/2]))
                if i >= word.entries.count * 2 && i.isMultiple(of: 2) {
                    var units = [UniChar](repeating: 0, count: 4)
                    var n = 0
                    event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &n, unicodeString: &units)
                    inserted += String(decoding: units.prefix(n), as: UTF16.self)
                }
            }
            #expect(inserted == replacement)
        }
    }

    @Test("A host that ignores duplicate key-downs still receives the full word before Space")
    func overlappingSpace() throws {
        // Model N↓ Space↓ N↑ and W↓ Space↓ W↑. The physical release is still
        // queued when the tap posts the correction ahead of the original Space.
        let cases = [
            (fixture(), "привет", 1),
            (fixture(text: "тщц", codes: [45, 31, 13]), "now", 1),
            (fixture(text: "фы", codes: [0, 1]), "as", 2),
            (fixture(text: "руддщ", codes: [4, 14, 37, 37, 31]), "hello", 2)
        ]
        for app in InlineWordEdit.supportedApps {
            for (word, replacement, count) in cases {
                let held = Set(word.keyCodes.suffix(count))
                let events = try #require(InlineWordEdit.events(app: app, word: word, replacement: replacement,
                                                               heldKeys: held))
                var down = held
                var field = "prefix " + word.text
                for event in events {
                    let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                    if event.type == .keyUp { down.remove(code); continue }
                    guard down.insert(code).inserted else { continue }
                    if code == WordBuffer.KeyCode.backspace {
                        _ = field.popLast()
                    } else {
                        var units = [UniChar](repeating: 0, count: 64)
                        var length = 0
                        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
                        field += String(decoding: units.prefix(length), as: UTF16.self)
                    }
                }
                field.append(" ")
                #expect(field == "prefix " + replacement + " ", "\(app)")
                #expect(down == held, "\(app)")
            }
        }
    }

    @MainActor
    @Test("Releases before and after Space are distinguished without interrupting the correction")
    func keyUpOrder() {
        let monitor = GlobalKeyMonitor()
        var heldAtSpace: [Set<UInt16>] = []
        var inputs = 0
        monitor.onPhysicalInput = { inputs += 1 }
        monitor.onWordCommitted = { [weak monitor] word, boundary in
            #expect(word.text == "now")
            #expect(boundary == self.space)
            heldAtSpace.append(monitor?.heldWordKeys ?? [])
            return false
        }
        for count in 0...3 {
            let codes: [UInt16] = [45, 31, 13]
            for (code, letter) in zip(codes, "now") {
                monitor.handleKeyDown(keyCode: code, character: String(letter))
                if !codes.suffix(count).contains(code) { monitor.handleKeyUp(keyCode: code) }
            }
            #expect(!monitor.handleKeyDown(keyCode: 49, character: " "))
            #expect(monitor.heldWordKeys.isEmpty)
            for code in codes.suffix(count) { monitor.handleKeyUp(keyCode: code) }
        }
        #expect(heldAtSpace == [[], [13], [31, 13], [45, 31, 13]])
        #expect(inputs == 16)
        monitor.handleKeyDown(keyCode: 0, character: "a")
        monitor.isProtectedApp = true
        #expect(monitor.heldWordKeys.isEmpty)
        monitor.handleKeyDown(keyCode: 1, character: "s")
        #expect(monitor.heldWordKeys.isEmpty)
    }

    @Test("Herdr sends a complete word in one key pair, even at a zero-delay Space")
    func herdrWord() throws {
        let cases = [
            (fixture(), "привет"),
            (fixture(text: "руддщ", codes: [4, 14, 37, 37, 31]), "hello"),
            (fixture(text: "Ghbdtn"), "Привет"),
            (fixture(text: "na", codes: [45, 0]), "тф"),
            (fixture(text: String(repeating: "n", count: 48), codes: Array(repeating: 45, count: 48)), String(repeating: "т", count: 48))
        ]
        for (word, text) in cases {
            #expect(InlineWordEdit.accepts(app: "dev.herdr.app", field: .opaque, word: word, replacement: text, boundary: space))
            let events = try #require(InlineWordEdit.events(app: "dev.herdr.app", word: word, replacement: text,
                                                           heldKeys: Set(word.keyCodes.suffix(1))))
            #expect(events.count == word.entries.count * 2 + 2)
            for (i, event) in events.enumerated() {
                #expect(event.type == (i.isMultiple(of: 2) ? .keyDown : .keyUp))
                #expect(event.getIntegerValueField(.eventSourceUserData) == RetroactiveCorrector.syntheticEventMagicTag)
                let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                if i < word.entries.count * 2 {
                    #expect(code == WordBuffer.KeyCode.backspace)
                    continue
                }
                #expect(code != word.entries.last?.keyCode)
                #expect(code != WordBuffer.KeyCode.space)
                var buffer = [UniChar](repeating: 0, count: 64)
                var length = 0
                event.keyboardGetUnicodeString(maxStringLength: buffer.count, actualStringLength: &length, unicodeString: &buffer)
                #expect(String(decoding: buffer.prefix(length), as: UTF16.self) == text)
            }
        }
        #expect(InlineWordEdit.events(app: "dev.herdr.app", word: fixture(), replacement: "приве", heldKeys: []) == nil)
    }

    @MainActor
    @Test("Herdr grave commands do not suspend detection as Markdown")
    func gravePrefix() {
        let monitor = GlobalKeyMonitor()
        monitor.usesGravePrefix = true
        monitor.handleKeyDown(keyCode: 50, character: "`")
        monitor.handleKeyDown(keyCode: 45, character: "n")
        #expect(!monitor.isInsideInlineCode)
        #expect(monitor.currentBufferedEntries.isEmpty)
        monitor.handleKeyDown(keyCode: 5, character: "g")
        #expect(monitor.currentWordSnapshot.word == "g")
        monitor.usesGravePrefix = false
        monitor.handleKeyDown(keyCode: 50, character: "`")
        #expect(monitor.isInsideInlineCode)
    }
}
