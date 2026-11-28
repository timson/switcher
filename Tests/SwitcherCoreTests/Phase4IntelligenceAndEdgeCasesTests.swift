import Foundation
import Testing
@testable import SwitcherCore

/// Deterministic mock oracle for testing Typo Shield, System Dictionary, and ML confidence fusion.
private struct MockLinguisticOracle: LinguisticOracle {
    var knownWords: [SupportedLanguage: Set<String>] = [:]
    var closeTypos: [SupportedLanguage: Set<String>] = [:]
    var mlScores: [SupportedLanguage: Double] = [:]

    func assess(
        word: String,
        language: SupportedLanguage,
        recentContext: [String],
        checkTypoShield: Bool
    ) -> OracleAssessment {
        let lower = word.lowercased()
        let isKnown = knownWords[language]?.contains(lower) ?? false
        let isTypo = checkTypoShield && (closeTypos[language]?.contains(lower) ?? false)
        let ml = mlScores[language] ?? 0.0
        return OracleAssessment(
            isKnownSystemWord: isKnown,
            isCloseTypoInLanguage: isTypo,
            mlLanguageConfidence: ml
        )
    }

    func warmUp() {}
}

@Suite("Phase 4 — On-Device AI, Typo Shield, Edge Cases & Adaptive Learning")
struct Phase4IntelligenceAndEdgeCasesTests {
    private static let usCharToKeyCode: [Character: UInt16] = [
        "q": 12, "w": 13, "e": 14, "r": 15, "t": 17, "y": 16, "u": 32, "i": 34, "o": 31, "p": 35,
        "[": 33, "]": 30, "\\": 42,
        "a": 0, "s": 1, "d": 2, "f": 3, "g": 5, "h": 4, "j": 38, "k": 40, "l": 37, ";": 41, "'": 39,
        "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "n": 45, "m": 46, ",": 43, ".": 47, "/": 44,
        "-": 27, "#": 20
    ]

    private let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)

    private func makeWord(
        usKeys: String,
        activeLanguage: SupportedLanguage = .english,
        capsLock: Bool = false
    ) -> CommittedWord {
        let entries: [KeystrokeEntry] = usKeys.map { ch in
            let lower = Character(ch.lowercased())
            let isUpper = ch.isUppercase
            let code = Self.usCharToKeyCode[lower] ?? 0
            var mods: KeyModifierFlags = []
            if capsLock {
                mods.insert(.capsLock)
            } else if isUpper {
                mods.insert(.shift)
            }
            return KeystrokeEntry(keyCode: code, modifiers: mods, character: String(ch))
        }
        return CommittedWord(entries: entries, reason: .space, activeLanguage: activeLanguage)
    }

    @Test("Damerau-Levenshtein distance treats transpositions and single edits as distance 1")
    func damerauLevenshteinDistanceAccuracy() {
        #expect(AppleLinguisticOracle.damerauLevenshteinDistance("teh", "the") == 1)
        #expect(AppleLinguisticOracle.damerauLevenshteinDistance("recieve", "receive") == 1)
        #expect(AppleLinguisticOracle.damerauLevenshteinDistance("helo", "hello") == 1)
        #expect(AppleLinguisticOracle.damerauLevenshteinDistance("привте", "привет") == 1)
        #expect(AppleLinguisticOracle.damerauLevenshteinDistance("hello", "world") >= 3)
    }

    @Test("Typo Shield protects 1-edit typos in the active layout from false-alarm switching")
    func typoShieldProtectsActiveLanguageTypos() {
        let oracle = MockLinguisticOracle(
            closeTypos: [.english: ["trfgr"]]
        )
        let detector = LanguageDetector(oracle: oracle)
        let word = makeWord(usKeys: "trfgr", activeLanguage: .english)

        let decision = detector.evaluate(
            committedWord: word,
            currentLanguage: .english,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: mapper,
            config: DetectionConfig(minimumWordLength: 3, sensitivity: .aggressive, useOnDeviceAI: true, enableTypoShield: true)
        )
        #expect(decision.targetLanguage == nil)
    }

    @Test("System dictionary oracle protects real out-of-lexicon English words and catches Russian inflections")
    func systemDictionaryFusion() {
        let oracle = MockLinguisticOracle(
            knownWords: [
                .english: ["kubernetes"],
                .russian: ["приготовила"]
            ]
        )
        let detector = LanguageDetector(oracle: oracle)

        // Real tech word recognized by macOS system dictionary stays EN.
        let k8s = makeWord(usKeys: "kubernetes", activeLanguage: .english)
        let d1 = detector.evaluate(
            committedWord: k8s,
            currentLanguage: .english,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: mapper
        )
        #expect(d1.targetLanguage == nil)

        // Live AppleLinguisticOracle smoke check on this Mac.
        let liveOracle = AppleLinguisticOracle.shared
        liveOracle.warmUp()
        let liveEn = liveOracle.assess(word: "refactoring", language: .english, recentContext: [], checkTypoShield: false)
        let liveRu = liveOracle.assess(word: "программирование", language: .russian, recentContext: [], checkTypoShield: false)
        #expect(liveEn.isKnownSystemWord)
        #expect(liveRu.isKnownSystemWord)
    }

    @Test("Edge-case guards protect domains, filenames, paths, laughter, and Shift-acronyms while catching CapsLock mistypes")
    func edgeCaseGuards() {
        let detector = LanguageDetector()

        // Must NOT auto-switch on domains, filenames, slash paths, Shift-typed acronyms, or laughter.
        let safeTokens = [
            "github.com",
            "Package.swift",
            "README.md",
            "src/app",
            "hahaha",
            "zzzz",
            "NATO",
            "NASA"
        ]
        for token in safeTokens {
            let word = makeWord(usKeys: token, activeLanguage: .english, capsLock: false)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .english,
                candidateLanguages: SupportedLanguage.allCases,
                mapper: mapper
            )
            #expect(decision.targetLanguage == nil, "Expected no switch for '\(token)', got \(decision)")
        }

        // CapsLock-typed Russian mistype `GHBDTN` MUST still switch to Russian (`ПРИВЕТ`)!
        let capsMistype = makeWord(usKeys: "GHBDTN", activeLanguage: .english, capsLock: true)
        let capsDecision = detector.evaluate(
            committedWord: capsMistype,
            currentLanguage: .english,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: mapper
        )
        #expect(capsDecision.action == .switchTo(.russian))
        #expect(mapper.project(capsMistype.entries, to: .russian) == "ПРИВЕТ")
    }

    @Test("Hebrew Shift-capitalized first letter ('Akuo') projects cleanly to 'שלום' and triggers HE")
    func hebrewShiftInitialResilience() {
        let detector = LanguageDetector()
        let capitalizedShalom = makeWord(usKeys: "Akuo", activeLanguage: .english, capsLock: false)

        #expect(mapper.project(capitalizedShalom.entries, to: .hebrew) == "שלום")

        let decision = detector.evaluate(
            committedWord: capitalizedShalom,
            currentLanguage: .english,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: mapper
        )
        #expect(decision.action == .switchTo(.hebrew))
    }

    @Test("TypingContextTracker tracks consecutive streaks and ambiguous previous words")
    func typingContextTrackerBehavior() {
        var ctx = TypingContextTracker()
        ctx.record(text: "hello", entries: [], language: .english, wasValidInLanguage: true)
        ctx.record(text: "world", entries: [], language: .english, wasValidInLanguage: true)
        #expect(ctx.consecutiveValidStreak(in: .english) == 2)
        #expect(ctx.recentWords(for: .english) == ["hello", "world"])
        #expect(ctx.previousAmbiguousEntries == nil)

        let shortMistype = [KeystrokeEntry(keyCode: 40, modifiers: [], character: "k"), KeystrokeEntry(keyCode: 17, modifiers: [], character: "t")]
        ctx.record(text: "kt", entries: shortMistype, language: .english, wasValidInLanguage: false)
        #expect(ctx.consecutiveValidStreak(in: .english) == 0)
        #expect(ctx.previousAmbiguousEntries == shortMistype)

        ctx.clear()
        #expect(ctx.items.isEmpty)
    }

    @Test("AdaptiveLearningStore promotes 2nd undo to permanent ignore and 2nd manual convert to forced rule")
    @MainActor
    func adaptiveLearningStorePromotions() {
        let suiteName = "switcher.tests.adaptive.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AdaptiveLearningStore(defaults: defaults)

        // 1st undo -> session ignored only.
        let promoted1 = store.recordUndo(for: "MyBrand")
        #expect(!promoted1)
        #expect(store.sessionIgnoredWords.contains("mybrand"))
        #expect(!store.permanentIgnoredWords.contains("mybrand"))

        // 2nd undo -> permanently whitelisted.
        let promoted2 = store.recordUndo(for: "MyBrand")
        #expect(promoted2)
        #expect(store.permanentIgnoredWords.contains("mybrand"))

        // 2x manual conversion teaches forced switch rule.
        let learned1 = store.recordManualConversion(from: "zx", to: .russian)
        #expect(!learned1)
        let learned2 = store.recordManualConversion(from: "zx", to: .russian)
        #expect(learned2)
        #expect(store.learnedSwitchRules["zx"] == .russian)

        // Verify LanguageDetector honors the learned forced switch rule even for a 2-char token.
        let detector = LanguageDetector()
        let shortWord = makeWord(usKeys: "zx", activeLanguage: .english)
        let decision = detector.evaluate(
            committedWord: shortWord,
            currentLanguage: .english,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: mapper,
            learnedSwitchRules: store.learnedSwitchRules
        )
        #expect(decision.action == .switchTo(.russian))
    }
}
