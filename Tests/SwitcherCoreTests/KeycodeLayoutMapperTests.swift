import Testing
@testable import SwitcherCore

@Suite("KeycodeLayoutMapper")
struct KeycodeLayoutMapperTests {
    /// Helper that builds `KeystrokeEntry` arrays from US QWERTY key characters.
    private static let usCharToKeyCode: [Character: UInt16] = [
        "q": 12, "w": 13, "e": 14, "r": 15, "t": 17, "y": 16, "u": 32, "i": 34, "o": 31, "p": 35,
        "[": 33, "]": 30, "\\": 42,
        "a": 0, "s": 1, "d": 2, "f": 3, "g": 5, "h": 4, "j": 38, "k": 40, "l": 37, ";": 41, "'": 39,
        "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "n": 45, "m": 46, ",": 43, ".": 47, "/": 44
    ]

    private func entries(forUSKeys keys: String) -> [KeystrokeEntry] {
        keys.map { ch in
            let lower = Character(ch.lowercased())
            let shifted = ch.isUppercase
            let code = Self.usCharToKeyCode[lower] ?? 0
            return KeystrokeEntry(
                keyCode: code,
                modifiers: shifted ? [.shift] : [],
                character: String(ch)
            )
        }
    }

    @Test("Projects physical ANSI keycodes simultaneously across EN, Standard RU, and HE")
    func projectsAcrossAllThreeLayouts() {
        let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)

        // "ghbdtn" -> EN "ghbdtn", RU "привет", HE "עינגאמ"
        let privet = mapper.projectAll(entries(forUSKeys: "ghbdtn"))
        #expect(privet[.english] == "ghbdtn")
        #expect(privet[.russian] == "привет")
        #expect(privet[.hebrew] == "עינגאמ")

        // "akuo" -> EN "akuo", RU "флгщ", HE "שלום"
        let shalom = mapper.projectAll(entries(forUSKeys: "akuo"))
        #expect(shalom[.english] == "akuo")
        #expect(shalom[.russian] == "флгщ")
        #expect(shalom[.hebrew] == "שלום")

        // Punctuation keys that map to letters: ";bpym" -> RU "жизнь", ",usv" -> HE "תודה"
        #expect(mapper.project(entries(forUSKeys: ";bpym"), to: .russian) == "жизнь")
        #expect(mapper.project(entries(forUSKeys: ",usv"), to: .hebrew) == "תודה")
    }

    @Test("Supports Russian Phonetic layout profile")
    func supportsRussianPhoneticProfile() {
        let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianPhonetic)
        #expect(mapper.project(entries(forUSKeys: "privet"), to: .russian) == "привет")
        #expect(mapper.project(entries(forUSKeys: "spasibo"), to: .russian) == "спасибо")
    }
}
