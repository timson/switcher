import Foundation
import Testing
@testable import SwitcherCore

private struct AmbiguousOracle: LinguisticOracle {
    let known: [SupportedLanguage: Set<String>]

    func assess(
        word: String,
        language: SupportedLanguage,
        recentContext: [String],
        checkTypoShield: Bool
    ) -> OracleAssessment {
        let hit = known[language]?.contains(word.lowercased()) ?? false
        return OracleAssessment(isKnownSystemWord: hit, isCloseTypoInLanguage: false, mlLanguageConfidence: 0.0)
    }

    func warmUp() {}
}

@Suite("Phase 8 — Trailing Punctuation, Modifier Triggers, Password Managers, Double Capitals & Updates")
struct Phase8PrecisionAndModifierTests {
    private static let usCharToKeyCode: [Character: UInt16] = [
        "q": 12, "w": 13, "e": 14, "r": 15, "t": 17, "y": 16, "u": 32, "i": 34, "o": 31, "p": 35,
        "a": 0, "s": 1, "d": 2, "f": 3, "g": 5, "h": 4, "j": 38, "k": 40, "l": 37, ";": 41, "'": 39,
        "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "n": 45, "m": 46, ",": 43, ".": 47, "/": 44
    ]

    private let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)

    private func makeWord(usKeys: String, activeLanguage: SupportedLanguage) -> CommittedWord {
        let entries: [KeystrokeEntry] = usKeys.map { ch in
            let lower = Character(ch.lowercased())
            let code = Self.usCharToKeyCode[lower] ?? 0
            let single = KeystrokeEntry(keyCode: code, modifiers: ch.isUppercase ? [.shift] : [], character: String(ch))
            let produced = mapper.project([single], to: activeLanguage)
            return KeystrokeEntry(keyCode: code, modifiers: ch.isUppercase ? [.shift] : [], character: produced)
        }
        return CommittedWord(entries: entries, reason: .space, activeLanguage: activeLanguage)
    }

    @Test("Preserves trailing punctuation on 'ghbdtn,' -> 'привет,' instead of 'приветб'")
    func preservesTrailingPunctuation() {
        let detector = LanguageDetector()
        let word = makeWord(usKeys: "ghbdtn,", activeLanguage: .english)
        let decision = detector.evaluate(
            committedWord: word,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )

        #expect(decision.action == .switchTo(.russian))
        #expect(decision.winningCandidate?.resolvedReplacementText == "привет,")
    }

    @Test("Skips genuinely ambiguous trailing punctuation like 'levf.' ('думаю' vs 'дума.')")
    func skipsAmbiguousTrailingPunctuation() {
        let oracle = AmbiguousOracle(known: [.russian: ["думаю", "дума"]])
        let detector = LanguageDetector(oracle: oracle)
        let word = makeWord(usKeys: "levf.", activeLanguage: .english)

        let decision = detector.evaluate(
            committedWord: word,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(decision.targetLanguage == nil)
    }

    @Test("ModifierTriggerDetector detects single Right Option, Left/Right Command, and Ctrl+Shift without misfires")
    func modifierTriggerDetectorBehavior() {
        var detector = ModifierTriggerDetector(maxHoldSeconds: 0.45)

        // 1. Clean Right Option tap (keyCode 61)
        #expect(detector.handleFlagsChanged(keyCode: 61, modifiers: [.option], timestamp: 1.00) == nil)
        #expect(detector.handleFlagsChanged(keyCode: 61, modifiers: [], timestamp: 1.12) == .singleModifierTap(.rightOption))

        // 2. Clean Left Command tap (keyCode 55) vs Right Command (keyCode 54)
        #expect(detector.handleFlagsChanged(keyCode: 55, modifiers: [.command], timestamp: 2.00) == nil)
        #expect(detector.handleFlagsChanged(keyCode: 55, modifiers: [], timestamp: 2.10) == .singleModifierTap(.leftCommand))

        #expect(detector.handleFlagsChanged(keyCode: 54, modifiers: [.command], timestamp: 3.00) == nil)
        #expect(detector.handleFlagsChanged(keyCode: 54, modifiers: [], timestamp: 3.10) == .singleModifierTap(.rightCommand))

        // 3. Command+C (intervening key) must NOT fire!
        #expect(detector.handleFlagsChanged(keyCode: 55, modifiers: [.command], timestamp: 4.00) == nil)
        detector.handleOtherInput()
        #expect(detector.handleFlagsChanged(keyCode: 55, modifiers: [], timestamp: 4.10) == nil)

        // 4. Holding modifier too long (> 0.45s) must NOT fire!
        #expect(detector.handleFlagsChanged(keyCode: 61, modifiers: [.option], timestamp: 5.00) == nil)
        #expect(detector.handleFlagsChanged(keyCode: 61, modifiers: [], timestamp: 5.80) == nil)

        // 5. Windows-style Ctrl+Shift chord
        #expect(detector.handleFlagsChanged(keyCode: 59, modifiers: [.control], timestamp: 6.00) == nil)
        #expect(detector.handleFlagsChanged(keyCode: 56, modifiers: [.control, .shift], timestamp: 6.05) == nil)
        #expect(detector.handleFlagsChanged(keyCode: 56, modifiers: [.control], timestamp: 6.15) == nil)
        #expect(detector.handleFlagsChanged(keyCode: 59, modifiers: [], timestamp: 6.20) == .modifierChord([.control, .shift]))
    }

    @Test("Password managers are unconditionally protected from auto-switching")
    @MainActor
    func passwordManagersAlwaysProtected() {
        let suiteName = "switcher.tests.p8.pw.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = AppExclusionManager(defaults: defaults)
        for bundleID in ["com.apple.Passwords", "com.1password.1password", "com.bitwarden.desktop", "org.keepassxc.keepassxc"] {
            #expect(manager.isExcluded(bundleIdentifier: bundleID))
            manager.updateFrontmostApplication(bundleIdentifier: bundleID, localizedName: "Vault")
            #expect(manager.isFrontmostAppExcluded)
        }
    }

    @Test("DoubleCapitalFixer fixes 'ПРивет' and 'HEllo' without touching acronyms or brands")
    func doubleCapitalFixerAccuracy() {
        #expect(DoubleCapitalFixer.fixIfNeeded("ПРивет") == "Привет")
        #expect(DoubleCapitalFixer.fixIfNeeded("HEllo") == "Hello")
        #expect(DoubleCapitalFixer.fixIfNeeded("СПасибо,") == "Спасибо,")

        // Must leave normal words, acronyms, camelCase/PascalCase, and brands untouched.
        #expect(DoubleCapitalFixer.fixIfNeeded("Привет") == nil)
        #expect(DoubleCapitalFixer.fixIfNeeded("Hello") == nil)
        #expect(DoubleCapitalFixer.fixIfNeeded("USA") == nil)
        #expect(DoubleCapitalFixer.fixIfNeeded("NSApp") == nil)
        #expect(DoubleCapitalFixer.fixIfNeeded("CGEvent") == nil)
        #expect(DoubleCapitalFixer.fixIfNeeded("iPhone") == nil)
        #expect(DoubleCapitalFixer.fixIfNeeded("GitHub") == nil)
    }

    @Test("BrandWords recognizes mistyped brands and target-word Always Convert derives mistyped triggers")
    @MainActor
    func brandWordsAndAlwaysConvertTargetWord() {
        let detector = LanguageDetector()
        // Typing "Telegram" on RU layout ("Еудупкфь") switches RU -> EN!
        let mistypedBrand = makeWord(usKeys: "Telegram", activeLanguage: .russian)
        let d = detector.evaluate(
            committedWord: mistypedBrand,
            currentLanguage: .russian,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(d.action == .switchTo(.english))

        // Friendly "Always Convert" target word entry: "деплой" -> derives "ltgkjq" -> .russian
        let suiteName = "switcher.tests.p8.always.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let learner = AdaptiveLearningStore(defaults: defaults)
        let added = learner.addAlwaysConvertTargetWord(
            "деплой",
            targetLanguage: .russian,
            sourceLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(added == 1)
        #expect(learner.learnedSwitchRules["ltgkjq"] == .russian)
    }

    @Test("UpdateChecker compares semantic versions accurately")
    func updateCheckerSemverComparison() {
        #expect(UpdateChecker.isVersion("0.8.0", newerThan: "0.7.0"))
        #expect(UpdateChecker.isVersion("1.0.0", newerThan: "0.9.9"))
        #expect(UpdateChecker.isVersion("0.8.1", newerThan: "0.8.0"))
        #expect(!UpdateChecker.isVersion("0.8.0", newerThan: "0.8.0"))
        #expect(!UpdateChecker.isVersion("0.7.9", newerThan: "0.8.0"))
    }
}
