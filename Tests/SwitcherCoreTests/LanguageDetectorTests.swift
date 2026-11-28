import Testing
@testable import SwitcherCore

@Suite("LanguageDetector")
struct LanguageDetectorTests {
    private static let usCharToKeyCode: [Character: UInt16] = [
        "q": 12, "w": 13, "e": 14, "r": 15, "t": 17, "y": 16, "u": 32, "i": 34, "o": 31, "p": 35,
        "[": 33, "]": 30, "\\": 42,
        "a": 0, "s": 1, "d": 2, "f": 3, "g": 5, "h": 4, "j": 38, "k": 40, "l": 37, ";": 41, "'": 39,
        "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "n": 45, "m": 46, ",": 43, ".": 47, "/": 44,
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
        "-": 27, "=": 24
    ]

    private let detector = LanguageDetector()
    private let standardMapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)
    private let phoneticMapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianPhonetic)

    /// Simulates typing physical US keys while `activeLanguage` is selected in macOS.
    private func makeCommittedWord(
        usKeys: String,
        activeLanguage: SupportedLanguage,
        mapper: KeycodeLayoutMapper? = nil,
        reason: WordBoundaryReason = .space
    ) -> CommittedWord {
        let activeMapper = mapper ?? standardMapper
        let rawEntries: [KeystrokeEntry] = usKeys.map { ch in
            let lower = Character(ch.lowercased())
            let shifted = ch.isUppercase
            let keyCode = Self.usCharToKeyCode[lower] ?? 0
            let single = KeystrokeEntry(
                keyCode: keyCode,
                modifiers: shifted ? [.shift] : [],
                character: String(ch)
            )
            let produced = activeMapper.project([single], to: activeLanguage)
            return KeystrokeEntry(
                keyCode: keyCode,
                modifiers: shifted ? [.shift] : [],
                character: produced
            )
        }
        return CommittedWord(
            entries: rawEntries,
            reason: reason,
            activeLanguage: activeLanguage
        )
    }

    // MARK: - Mistyped Words -> Auto-Switch

    @Test("Detects Russian words typed on English layout (Standard JCUKEN)")
    func detectsRussianOnEnglishStandard() {
        let cases = [
            "ghbdtn",            // привет (dict)
            "cgfcb,j",           // спасибо (dict + ',' -> 'б')
            ";bpym",             // жизнь (dict + leading ';' -> 'ж')
            "ghjuhfvvbhjdfybt"   // программирование (non-dict, pure n-gram!)
        ]
        for keys in cases {
            let word = makeCommittedWord(usKeys: keys, activeLanguage: .english)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .english,
                candidateLanguages: SupportedLanguage.allCases,
                mapper: standardMapper
            )
            #expect(decision.action == .switchTo(.russian), "Expected RU for '\(keys)', got \(decision)")
        }
    }

    @Test("Detects Russian words typed on English layout (Russian Phonetic)")
    func detectsRussianOnEnglishPhonetic() {
        // In Apple Russian Phonetic: 'h' -> 'х', 'w' -> 'ш' ("horowo" -> "хорошо")
        for keys in ["privet", "spasibo", "horowo"] {
            let word = makeCommittedWord(usKeys: keys, activeLanguage: .english, mapper: phoneticMapper)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .english,
                candidateLanguages: SupportedLanguage.allCases,
                mapper: phoneticMapper
            )
            #expect(decision.action == .switchTo(.russian), "Expected RU (Phonetic) for '\(keys)', got \(decision)")
        }
    }

    @Test("Detects Hebrew words typed on English layout")
    func detectsHebrewOnEnglish() {
        let cases = [
            "akuo",    // שלום (dict)
            ",usv",    // תודה (dict + leading ',' -> 'ת')
            "tpar",    // אפשר (dict)
            "njacho"   // מחשבים (non-dict plural, n-grams + final ם)
        ]
        for keys in cases {
            let word = makeCommittedWord(usKeys: keys, activeLanguage: .english)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .english,
                candidateLanguages: SupportedLanguage.allCases,
                mapper: standardMapper
            )
            #expect(decision.action == .switchTo(.hebrew), "Expected HE for '\(keys)', got \(decision)")
        }
    }

    @Test("Detects English words typed on Russian layout")
    func detectsEnglishOnRussian() {
        for keys in ["hello", "computer", "meeting", "building"] {
            let word = makeCommittedWord(usKeys: keys, activeLanguage: .russian)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .russian,
                candidateLanguages: SupportedLanguage.allCases,
                mapper: standardMapper
            )
            #expect(decision.action == .switchTo(.english), "Expected EN for '\(keys)' on RU, got \(decision)")
        }
    }

    @Test("Detects English words typed on Hebrew layout")
    func detectsEnglishOnHebrew() {
        for keys in ["hello", "computer", "world", "keyboard"] {
            let word = makeCommittedWord(usKeys: keys, activeLanguage: .hebrew)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .hebrew,
                candidateLanguages: SupportedLanguage.allCases,
                mapper: standardMapper
            )
            #expect(decision.action == .switchTo(.english), "Expected EN for '\(keys)' on HE, got \(decision)")
        }
    }

    @Test("Detects direct Russian <-> Hebrew mistypes without English")
    func detectsRussianHebrewCrossMistypes() {
        // Typing Hebrew "שלום" (keys: akuo) while RU layout is active ("флгщ")
        let heOnRu = makeCommittedWord(usKeys: "akuo", activeLanguage: .russian)
        let d1 = detector.evaluate(
            committedWord: heOnRu,
            currentLanguage: .russian,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: standardMapper
        )
        #expect(d1.action == .switchTo(.hebrew))

        // Typing Russian "привет" (keys: ghbdtn) while HE layout is active ("עינגאמ")
        let ruOnHe = makeCommittedWord(usKeys: "ghbdtn", activeLanguage: .hebrew)
        let d2 = detector.evaluate(
            committedWord: ruOnHe,
            currentLanguage: .hebrew,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: standardMapper
        )
        #expect(d2.action == .switchTo(.russian))
    }

    // MARK: - False-Positive Protection

    @Test("Never switches away from valid words or developer tokens in active layout")
    func preservesValidWordsInCurrentLayout() {
        let validEN = ["hello", "hello,", "cat.", "don't", "git", "ssh", "swift", "macos", "meeting"]
        for keys in validEN {
            let word = makeCommittedWord(usKeys: keys, activeLanguage: .english)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .english,
                candidateLanguages: SupportedLanguage.allCases,
                mapper: standardMapper
            )
            #expect(decision.targetLanguage == nil, "Should keep EN for '\(keys)', got \(decision)")
        }

        // Valid Russian words typed on RU layout
        for keys in ["ghbdtn", "cgfcb,j", ";bpym"] {
            let word = makeCommittedWord(usKeys: keys, activeLanguage: .russian)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .russian,
                candidateLanguages: SupportedLanguage.allCases,
                mapper: standardMapper
            )
            #expect(decision.targetLanguage == nil, "Should keep RU for '\(keys)', got \(decision)")
        }

        // Valid Hebrew words typed on HE layout
        for keys in ["akuo", ",usv", "tpar"] {
            let word = makeCommittedWord(usKeys: keys, activeLanguage: .hebrew)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .hebrew,
                candidateLanguages: SupportedLanguage.allCases,
                mapper: standardMapper
            )
            #expect(decision.targetLanguage == nil, "Should keep HE for '\(keys)', got \(decision)")
        }
    }

    @Test("Skips technical tokens, digits, camelCase, Escape boundaries, and disabled languages")
    func skipsTechnicalTokensAndRespectsConfig() {
        // Digits
        let numeric = makeCommittedWord(usKeys: "v2", activeLanguage: .english)
        #expect(detector.evaluate(committedWord: numeric, currentLanguage: .english, candidateLanguages: SupportedLanguage.allCases, mapper: standardMapper).targetLanguage == nil)

        // camelCase
        let camel = makeCommittedWord(usKeys: "myVarName", activeLanguage: .english)
        #expect(detector.evaluate(committedWord: camel, currentLanguage: .english, candidateLanguages: SupportedLanguage.allCases, mapper: standardMapper).targetLanguage == nil)

        // Escape boundary should not trigger auto-switch even on mistyped word
        let escaped = makeCommittedWord(usKeys: "ghbdtn", activeLanguage: .english, reason: .escape)
        #expect(detector.evaluate(committedWord: escaped, currentLanguage: .english, candidateLanguages: SupportedLanguage.allCases, mapper: standardMapper).targetLanguage == nil)

        // Punctuation boundary DOES trigger auto-switch
        let punctuated = makeCommittedWord(usKeys: "ghbdtn", activeLanguage: .english, reason: .punctuation)
        #expect(detector.evaluate(committedWord: punctuated, currentLanguage: .english, candidateLanguages: SupportedLanguage.allCases, mapper: standardMapper).action == .switchTo(.russian))

        // Disabled language (only EN + RU enabled): Hebrew word 'akuo' must not switch to HE
        let heDisabled = makeCommittedWord(usKeys: "akuo", activeLanguage: .english)
        #expect(detector.evaluate(committedWord: heDisabled, currentLanguage: .english, candidateLanguages: [.english, .russian], mapper: standardMapper).targetLanguage == nil)
    }
}
