import Foundation
import Testing
@testable import SwitcherCore

private struct Phase9MockOracle: LinguisticOracle {
    var known: [SupportedLanguage: Set<String>] = [:]

    func assess(
        word: String,
        language: SupportedLanguage,
        recentContext: [String],
        checkTypoShield: Bool
    ) -> OracleAssessment {
        let hit = known[language]?.contains(word.lowercased()) ?? false
        return OracleAssessment(
            isKnownSystemWord: hit,
            isCloseTypoInLanguage: false,
            mlLanguageConfidence: 0.0
        )
    }

    func warmUp() {}
}

@Suite("Phase 9 — Generic Precision, Cross-Script Recovery, Self-Learning Patterns & Two-Word Healing")
struct Phase9BilingualAndSelfLearningTests {
    private static let usCharToKeyCode: [Character: UInt16] = [
        "q": 12, "w": 13, "e": 14, "r": 15, "t": 17, "y": 16, "u": 32, "i": 34, "o": 31, "p": 35,
        "[": 33, "]": 30, "\\": 42,
        "a": 0, "s": 1, "d": 2, "f": 3, "g": 5, "h": 4, "j": 38, "k": 40, "l": 37, ";": 41, "'": 39,
        "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "n": 45, "m": 46, ",": 43, ".": 47, "/": 44,
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
        "-": 27, "=": 24
    ]

    private let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)

    private func makeEntries(usKeys: String, activeLanguage: SupportedLanguage) -> [KeystrokeEntry] {
        usKeys.map { ch in
            let lower = Character(ch.lowercased())
            let code = Self.usCharToKeyCode[lower] ?? 0
            let mods: KeyModifierFlags = ch.isUppercase ? [.shift] : []
            let single = KeystrokeEntry(keyCode: code, modifiers: mods, character: String(ch))
            let produced = mapper.project([single], to: activeLanguage)
            return KeystrokeEntry(keyCode: code, modifiers: mods, character: produced)
        }
    }

    private func makeWord(
        usKeys: String,
        activeLanguage: SupportedLanguage,
        reason: WordBoundaryReason = .space
    ) -> CommittedWord {
        CommittedWord(
            entries: makeEntries(usKeys: usKeys, activeLanguage: activeLanguage),
            reason: reason,
            activeLanguage: activeLanguage
        )
    }

    // MARK: - 1. Dual-Role Punctuation Symmetry

    @Test("Rule A: Dual-role punctuation tokens (nas.lan, nas.lna, .en, .env, let;s, yes,s) stay EN while real RU words with dual-role keys switch")
    func dualRolePunctuationSymmetry() {
        let oracle = Phase9MockOracle(known: [
            .russian: ["юмор", "сессию"]
        ])
        let detector = LanguageDetector(oracle: oracle)

        let mustStayEnglish = ["nas.lan", "nas.lna", ".en", ".env", "let;s", "yes,s"]
        for token in mustStayEnglish {
            let word = makeWord(usKeys: token, activeLanguage: .english)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .english,
                candidateLanguages: [.english, .russian],
                mapper: mapper
            )
            #expect(decision.targetLanguage == nil, "Expected '\(token)' to stay EN, got \(decision)")
        }

        // Real Russian words containing dual-role punctuation keys MUST still switch EN -> RU!
        let humor = makeWord(usKeys: ".vjh", activeLanguage: .english)
        let dHumor = detector.evaluate(
            committedWord: humor,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(dHumor.action == .switchTo(.russian))
        #expect(dHumor.winningCandidate?.resolvedReplacementText == "юмор")

        let session = makeWord(usKeys: "ctccb.", activeLanguage: .english)
        let dSession = detector.evaluate(
            committedWord: session,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(dSession.action == .switchTo(.russian))
        #expect(dSession.winningCandidate?.resolvedReplacementText == "сессию")

        let privetComma = makeWord(usKeys: "ghbdtn,", activeLanguage: .english)
        let dPrivet = detector.evaluate(
            committedWord: privetComma,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(dPrivet.action == .switchTo(.russian))
        #expect(dPrivet.winningCandidate?.resolvedReplacementText == "привет,")
    }

    // MARK: - 2. Short Pronounceable Word Guard

    @Test("Rule B: Short pronounceable EN token 'tim,' does not switch to obscure system-dict RU while 'xnj'/'rfr' switch")
    func shortPronounceableWordGuard() {
        // Simulate macOS NSSpellChecker recognizing "ешь" (projected from `tim`) as a system word
        // (not in curated Russian lexicon), while "tim" is not in the English mock dictionary.
        let oracle = Phase9MockOracle(known: [
            .russian: ["ешь", "ещь"]
        ])
        let detector = LanguageDetector(oracle: oracle)

        let timComma = makeWord(usKeys: "tim,", activeLanguage: .english)
        let dTim = detector.evaluate(
            committedWord: timComma,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(dTim.targetLanguage == nil, "Expected 'tim,' to stay EN, got \(dTim)")

        // Consonant-only / curated Russian 3-letter mistypes MUST still switch!
        let chto = makeWord(usKeys: "xnj", activeLanguage: .english)
        let dChto = detector.evaluate(
            committedWord: chto,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(dChto.action == .switchTo(.russian))
        #expect(dChto.winningCandidate?.resolvedReplacementText == "что")

        let kak = makeWord(usKeys: "rfr", activeLanguage: .english)
        let dKak = detector.evaluate(
            committedWord: kak,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(dKak.action == .switchTo(.russian))
        #expect(dKak.winningCandidate?.resolvedReplacementText == "как")
    }

    // MARK: - 3. Cross-Script Alphanumeric & Domain Recovery

    @Test("Rule C: Cross-script RU -> EN recovery catches 'йцут4', 'тфыюдфт', 'щзутмштщ' while EN originals stay EN")
    func crossScriptAlphanumericAndDomainRecovery() {
        let detector = LanguageDetector()

        // RU -> EN alphanumeric identifiers
        let ruAlnumCases: [(usKeys: String, expectedRU: String, expectedEN: String)] = [
            ("qwen4", "йцут4", "qwen4"),
            ("gpt4", "пзе4", "gpt4"),
            ("k8s", "л8ы", "k8s"),
            ("arm64", "фкь64", "arm64")
        ]
        for tc in ruAlnumCases {
            let word = makeWord(usKeys: tc.usKeys, activeLanguage: .russian)
            #expect(word.text == tc.expectedRU)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .russian,
                candidateLanguages: [.english, .russian],
                mapper: mapper
            )
            #expect(decision.action == .switchTo(.english), "Expected EN for '\(tc.expectedRU)', got \(decision)")
            #expect(decision.winningCandidate?.resolvedReplacementText == tc.expectedEN)
        }

        // RU -> EN domain recovery (`тфыюдфт` -> `nas.lan`)
        let ruDomain = makeWord(usKeys: "nas.lan", activeLanguage: .russian)
        #expect(ruDomain.text == "тфыюдфт")
        let dDomain = detector.evaluate(
            committedWord: ruDomain,
            currentLanguage: .russian,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(dDomain.action == .switchTo(.english))
        #expect(dDomain.winningCandidate?.resolvedReplacementText == "nas.lan")

        // RU -> EN technical AI/CLI word (`щзутмштщ` -> `openvino`)
        let ruOpenvino = makeWord(usKeys: "openvino", activeLanguage: .russian)
        #expect(ruOpenvino.text == "щзутмштщ")
        let dOpenvino = detector.evaluate(
            committedWord: ruOpenvino,
            currentLanguage: .russian,
            candidateLanguages: [.english, .russian],
            mapper: mapper
        )
        #expect(dOpenvino.action == .switchTo(.english))
        #expect(dOpenvino.winningCandidate?.resolvedReplacementText == "openvino")

        // Typing `qwen4` and `nas.lan` directly on EN must stay EN!
        for enSafe in ["qwen4", "nas.lan", "openvino"] {
            let enWord = makeWord(usKeys: enSafe, activeLanguage: .english)
            let dEn = detector.evaluate(
                committedWord: enWord,
                currentLanguage: .english,
                candidateLanguages: [.english, .russian],
                mapper: mapper
            )
            #expect(dEn.targetLanguage == nil, "Expected '\(enSafe)' on EN to stay EN, got \(dEn)")
        }
    }

    @Test("Native words and identifiers containing digits stay in their original layout")
    func nativeAlphanumericTokens() {
        let detector = LanguageDetector()
        let cases: [(String, SupportedLanguage, String)] = [
            ("ljv2", .russian, "дом2"),
            ("ntcn123", .russian, "тест123"),
            ("Ce-27", .russian, "Су-27"),
            ("Bdfy123", .russian, "Иван123"),
            ("akuo123", .hebrew, "שלום123")
        ]
        for (keys, language, expected) in cases {
            let word = makeWord(usKeys: keys, activeLanguage: language)
            #expect(word.text == expected)
            for dictionaryOnly in [false, true] {
                let decision = detector.evaluate(
                    committedWord: word,
                    currentLanguage: language,
                    candidateLanguages: [.english, language],
                    mapper: mapper,
                    config: DetectionConfig(requireDictionaryMatch: dictionaryOnly)
                )
                #expect(decision.targetLanguage == nil, "Unexpected conversion of \(expected)")
            }
        }
    }

    @Test("Identifier recovery respects length, explicit rules and manual conversion")
    func alphanumericRecoveryPolicy() {
        let detector = LanguageDetector()
        let config = DetectionConfig(minimumWordLength: 5, requireDictionaryMatch: true)
        let languages: [SupportedLanguage] = [.english, .russian]
        func detect(_ keys: String, rules: [String: SupportedLanguage] = [:]) -> DetectionDecision {
            detector.evaluate(
                committedWord: makeWord(usKeys: keys, activeLanguage: .russian),
                currentLanguage: .russian,
                candidateLanguages: languages,
                mapper: mapper,
                config: config,
                learnedSwitchRules: rules
            )
        }
        #expect(detect("gpt4").targetLanguage == nil)
        #expect(detect("gpt-4").winningCandidate?.resolvedReplacementText == "gpt-4")
        #expect(detect("Qwen4").winningCandidate?.resolvedReplacementText == "Qwen4")
        #expect(detect("ljv2", rules: ["дом2": .english]).targetLanguage == .english)
        let manual = detector.suggestManualTargetLanguage(
            entries: makeEntries(usKeys: "ljv2", activeLanguage: .russian),
            currentLanguage: .russian,
            candidateLanguages: [.russian, .hebrew, .english],
            mapper: mapper
        )
        #expect(manual == .english)
    }

    // MARK: - 4. Manual Convert Priority, Stem Scoring, Herdr Rule & Bottom-Center HUD

    @Test("Stem-aware suggestManualTargetLanguage picks EN over HE for 'йцут4' and 'тфыюдфт', and EN<->RU pair avoids HE jump")
    @MainActor
    func manualConvertStemScoringAndPairPriority() {
        let detector = LanguageDetector()
        let allThree: [SupportedLanguage] = [.english, .russian, .hebrew]

        let qwen4Entries = makeEntries(usKeys: "qwen4", activeLanguage: .russian)
        let target1 = detector.suggestManualTargetLanguage(
            entries: qwen4Entries,
            currentLanguage: .russian,
            candidateLanguages: allThree,
            mapper: mapper
        )
        #expect(target1 == .english)

        let nasLanEntries = makeEntries(usKeys: "nas.lan", activeLanguage: .russian)
        let target2 = detector.suggestManualTargetLanguage(
            entries: nasLanEntries,
            currentLanguage: .russian,
            candidateLanguages: allThree,
            mapper: mapper
        )
        #expect(target2 == .english)

        // With EN<->RU autoPair priority, converting an ambiguous token on EN picks RU (not HE) on 1st press.
        let suiteName = "switcher.tests.p9.pair.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let exclusions = AppExclusionManager(defaults: defaults)
        let herdrRule = exclusions.activeRule(for: "dev.herdr.app")
        #expect(herdrRule != nil)
        #expect(herdrRule?.mode == .forceEnglishWithAutoSwitch)
        #expect(herdrRule?.allowedLanguages == [.english, .russian])

        let autoPair = exclusions.effectiveAutoSwitchLanguages(
            globalAutoSwitch: [.english, .russian],
            installed: [.english, .russian, .hebrew]
        )
        #expect(autoPair == [.english, .russian])

        let ambiguousEntries = makeEntries(usKeys: "asdf", activeLanguage: .english)
        let firstPressTarget = detector.suggestManualTargetLanguage(
            entries: ambiguousEntries,
            currentLanguage: .english,
            candidateLanguages: autoPair,
            mapper: mapper
        )
        #expect(firstPressTarget == .russian)

        // Bottom-center MicroHUDPosition exists and round-trips through Codable.
        #expect(MicroHUDPosition.allCases.contains(.bottomCenter))
        #expect(MicroHUDPosition(rawValue: "bottom_center") == .bottomCenter)
    }

    // MARK: - 5. Self-Learning Pattern Engine & Dotfiles Persistence

    @Test("AdaptiveLearningStore generalizes punctuation stems, *.suffix, prefix*, trigrams, per-app margins, and dotfiles round-trip")
    @MainActor
    func selfLearningPatternEngineAndDotfiles() throws {
        let suiteName = "switcher.tests.p9.learning.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AdaptiveLearningStore(defaults: defaults)
        let detector = LanguageDetector()

        // 5a. Edge-punctuation stem normalization: undoing "tim," protects "tim", "tim.", "tim's".
        #expect(AdaptiveLearningStore.normalizeStem("  «Tim,»  ") == "tim")
        store.recordUndo(for: "tim,")
        let snapAfterTim = store.patternSnapshot()
        #expect(snapAfterTim.isProtectedToken("tim"))
        #expect(snapAfterTim.isProtectedToken("tim."))
        #expect(snapAfterTim.isProtectedToken("tim's"))

        // 5b. Suffix pattern learning: undoing 2 distinct stems sharing `.mycorp` generalizes to unseen `db.mycorp`!
        store.recordUndo(for: "nas.mycorp")
        #expect(!store.learnedProtectedSuffixes.contains("mycorp"))
        store.recordUndo(for: "git.mycorp")
        #expect(store.learnedProtectedSuffixes.contains("mycorp"))

        let snapAfterSuffix = store.patternSnapshot()
        #expect(snapAfterSuffix.isProtectedToken("db.mycorp"))

        // Direct `*.ext` / `.ext` registration via addPermanentIgnoredWord.
        store.addPermanentIgnoredWord("*.homelab")
        #expect(store.learnedProtectedSuffixes.contains("homelab"))
        #expect(store.patternSnapshot().isProtectedToken("router.homelab"))

        // Verify learned suffix also recovers cross-script RU -> EN (`тфыюьнцщкз` -> `nas.mycorp`)!
        let ruLearnedDomain = makeWord(usKeys: "nas.mycorp", activeLanguage: .russian)
        let dLearnedDomain = detector.evaluate(
            committedWord: ruLearnedDomain,
            currentLanguage: .russian,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            adaptivePatterns: snapAfterSuffix
        )
        #expect(dLearnedDomain.action == .switchTo(.english))
        #expect(dLearnedDomain.winningCandidate?.resolvedReplacementText == "nas.mycorp")

        // 5c. Prefix pattern learning: undoing "drenera" and "drenerad" promotes "drenera" and protects unseen variants!
        store.recordUndo(for: "drenera")
        #expect(!store.learnedProtectedPrefixes.contains("drenera"))
        store.recordUndo(for: "drenerad")
        #expect(store.learnedProtectedPrefixes.contains("drenera"))

        let snapAfterPrefix = store.patternSnapshot()
        #expect(snapAfterPrefix.isProtectedToken("drenera2"))
        #expect(snapAfterPrefix.isProtectedToken("drenerax"))
        #expect(!snapAfterPrefix.isProtectedToken("unrelated"))

        // 5d. Online character trigram bias & per-app dynamic confidence margin.
        let bundleID = "dev.example.console"
        store.recordUndo(
            for: "zorblax",
            originalLanguage: .english,
            falseTargetLanguage: .russian,
            falseProjectedWord: "ящкидфч",
            appBundleID: bundleID
        )
        let margin1 = store.perAppMarginBonus[bundleID] ?? 0.0
        #expect(abs(margin1 - 0.18) < 0.001)

        let trigramSnap = store.patternSnapshot(forBundleID: bundleID)
        #expect(trigramSnap.trigramScoreAdjustment(for: "zorblax", language: .english) > 0.0)
        #expect(trigramSnap.trigramScoreAdjustment(for: "ящкидфч", language: .russian) < 0.0)
        #expect(abs(trigramSnap.extraConfidenceMargin - 0.18) < 0.001)

        // Second undo raises margin to 0.36 (>= 0.35 -> Adaptive App Shield blocks non-dictionary switches).
        store.recordUndo(
            for: "flurbix",
            originalLanguage: .english,
            falseTargetLanguage: .russian,
            falseProjectedWord: "адгкишч",
            appBundleID: bundleID
        )
        let shieldedSnap = store.patternSnapshot(forBundleID: bundleID)
        #expect(shieldedSnap.extraConfidenceMargin >= 0.35)

        // Non-dictionary n-gram-only Russian word (`ghjuhfvvbhjdfybt` -> `программирование`, not in curated list, NullOracle)
        // is blocked when Adaptive App Shield is active, while curated dictionary words (`ghbdtn` -> `привет`) still work!
        let nonDictRu = makeWord(usKeys: "ghjuhfvvbhjdfybt", activeLanguage: .english)
        let dShieldBlocked = detector.evaluate(
            committedWord: nonDictRu,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            adaptivePatterns: shieldedSnap
        )
        #expect(dShieldBlocked.targetLanguage == nil)

        let dictRu = makeWord(usKeys: "ghbdtn", activeLanguage: .english)
        let dShieldAllowsDict = detector.evaluate(
            committedWord: dictRu,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            adaptivePatterns: shieldedSnap
        )
        #expect(dShieldAllowsDict.action == .switchTo(.russian))

        // Clean auto-switch decays the per-app margin by -0.03; reset clears it immediately.
        store.recordCleanAutoSwitch(in: bundleID)
        let decayed = store.perAppMarginBonus[bundleID] ?? 0.0
        #expect(abs(decayed - 0.33) < 0.001)
        store.resetPerAppMargin(for: bundleID)
        #expect(store.perAppMarginBonus[bundleID] == nil)

        // Manual conversion with convertedWord boosts target language trigrams.
        _ = store.recordManualConversion(from: "ltgkjq", to: .russian, convertedWord: "деплой")
        #expect(store.patternSnapshot().trigramScoreAdjustment(for: "деплой", language: .russian) > 0.0)

        // 5e. DotfilesConfigStore round-trips learned suffixes & prefixes AND decodes legacy v0.8.0 JSON without those keys.
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("switcher-p9-\(UUID().uuidString)")
            .appendingPathComponent("config.json")
        defer { try? FileManager.default.removeItem(at: tempFile.deletingLastPathComponent()) }

        let settingsA = AppSettings(defaults: defaults)
        let exclusionsA = AppExclusionManager(defaults: defaults)
        let dotfilesStore = DotfilesConfigStore(configURL: tempFile)

        let exported = DotfilesConfigStore.capture(settings: settingsA, exclusions: exclusionsA, adaptiveLearner: store)
        #expect(exported.adaptiveDictionary.learnedProtectedSuffixes.contains("mycorp"))
        #expect(exported.adaptiveDictionary.learnedProtectedSuffixes.contains("homelab"))
        #expect(exported.adaptiveDictionary.learnedProtectedPrefixes.contains("drenera"))
        try dotfilesStore.write(exported)

        let suiteB = "switcher.tests.p9.import.\(UUID().uuidString)"
        let defaultsB = UserDefaults(suiteName: suiteB)!
        defer { defaultsB.removePersistentDomain(forName: suiteB) }

        let imported = try dotfilesStore.read()
        let storeB = AdaptiveLearningStore(defaults: defaultsB)
        DotfilesConfigStore.apply(
            imported,
            to: AppSettings(defaults: defaultsB),
            exclusions: AppExclusionManager(defaults: defaultsB),
            adaptiveLearner: storeB
        )
        #expect(storeB.learnedProtectedSuffixes.contains("mycorp"))
        #expect(storeB.learnedProtectedSuffixes.contains("homelab"))
        #expect(storeB.learnedProtectedPrefixes.contains("drenera"))

        // Backwards-compatibility check: decode a v0.8.0 AdaptiveDictionarySnapshot JSON lacking new keys.
        let legacyJSON = Data("""
        {
          "permanentIgnoredWords": ["legacyword"],
          "learnedSwitchRules": { "zx": "ru" }
        }
        """.utf8)
        let decodedLegacy = try JSONDecoder().decode(
            SwitcherDotfilesConfig.AdaptiveDictionarySnapshot.self,
            from: legacyJSON
        )
        #expect(decodedLegacy.permanentIgnoredWords == ["legacyword"])
        #expect(decodedLegacy.learnedSwitchRules == ["zx": .russian])
        #expect(decodedLegacy.learnedProtectedSuffixes.isEmpty)
        #expect(decodedLegacy.learnedProtectedPrefixes.isEmpty)
    }

    @Test("Trigram snapshots remain immutable across learning, reload and reset")
    @MainActor
    func trigramSnapshotLifetime() {
        let suiteName = "switcher.tests.p9.weights.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(["abc": ["en": 0.25, "unknown": 0.5]], forKey: "switcher.adaptive.trigramWeights")
        let store = AdaptiveLearningStore(defaults: defaults)
        let original = store.patternSnapshot()
        #expect(original.trigramWeights == ["abc": [.english: 0.25]])

        store.recordUndo(for: "abc", originalLanguage: .english)
        let afterUndo = store.patternSnapshot()
        #expect((afterUndo.trigramWeights["abc"]?[.english] ?? 0) > 0.25)
        #expect(original.trigramWeights["abc"]?[.english] == 0.25)
        store.recordManualConversion(from: "vbh", to: .russian, convertedWord: "мир")
        let learned = store.patternSnapshot()
        #expect(learned.trigramWeights["мир"]?[.russian] == 0.12)
        #expect(afterUndo.trigramWeights["мир"] == nil)
        let reloaded = AdaptiveLearningStore(defaults: defaults)
        #expect(reloaded.patternSnapshot().trigramWeights == learned.trigramWeights)

        reloaded.clearAllLearnedData()
        #expect(reloaded.patternSnapshot().trigramWeights.isEmpty)
        #expect(AdaptiveLearningStore(defaults: defaults).patternSnapshot().trigramWeights.isEmpty)
        #expect(!learned.trigramWeights.isEmpty)
    }

    // MARK: - 6. Standalone Short Word Helper & Two-Word Healing Eligibility

    @Test("Standalone short-word helper and TypingContextTracker.previousShortHealCandidate identify 'yt'->'не' and 'd'->'в' while rejecting 'a'/'i'")
    func standaloneShortWordAndTwoWordHealing() {
        // Standalone short words
        #expect(LanguageLexicons.isStandaloneShortWord("a", in: .english))
        #expect(LanguageLexicons.isStandaloneShortWord("i", in: .english))
        #expect(LanguageLexicons.isStandaloneShortWord("to", in: .english))
        #expect(!LanguageLexicons.isStandaloneShortWord("d", in: .english))
        #expect(!LanguageLexicons.isStandaloneShortWord("yt", in: .english))

        #expect(LanguageLexicons.isStandaloneShortWord("в", in: .russian))
        #expect(LanguageLexicons.isStandaloneShortWord("и", in: .russian))
        #expect(LanguageLexicons.isStandaloneShortWord("не", in: .russian))
        #expect(LanguageLexicons.isStandaloneShortWord("на", in: .russian))
        #expect(!LanguageLexicons.isStandaloneShortWord("б", in: .russian))

        // Two-word healing candidate tracking: `yt ` -> `не`
        var ctx = TypingContextTracker()
        let ytEntries = makeEntries(usKeys: "yt", activeLanguage: .english)
        ctx.record(
            text: "yt",
            entries: ytEntries,
            language: .english,
            wasValidInLanguage: LanguageLexicons.isStandaloneShortWord("yt", in: .english),
            trailingBoundaryReason: .space
        )
        let ytCandidate = ctx.previousShortHealCandidate
        #expect(ytCandidate != nil)
        #expect(ytCandidate?.text == "yt")
        let ytProjected = mapper.project(ytCandidate!.entries, to: .russian)
        #expect(ytProjected == "не")
        #expect(LanguageLexicons.isStandaloneShortWord(ytProjected, in: .russian))
        #expect(!LanguageLexicons.isStandaloneShortWord("yt", in: .english))

        // Single-letter preposition: `d ` -> `в`
        ctx.clear()
        let dEntries = makeEntries(usKeys: "d", activeLanguage: .english)
        ctx.record(
            text: "d",
            entries: dEntries,
            language: .english,
            wasValidInLanguage: LanguageLexicons.isStandaloneShortWord("d", in: .english),
            trailingBoundaryReason: .space
        )
        let dCandidate = ctx.previousShortHealCandidate
        #expect(dCandidate != nil)
        let dProjected = mapper.project(dCandidate!.entries, to: .russian)
        #expect(dProjected == "в")
        #expect(LanguageLexicons.isStandaloneShortWord(dProjected, in: .russian))
        #expect(!LanguageLexicons.isStandaloneShortWord("d", in: .english))

        // Valid English short words ("a", "i") MUST NOT be marked as heal candidates.
        ctx.clear()
        for validEnShort in ["a", "i"] {
            let entries = makeEntries(usKeys: validEnShort, activeLanguage: .english)
            ctx.record(
                text: validEnShort,
                entries: entries,
                language: .english,
                wasValidInLanguage: LanguageLexicons.isStandaloneShortWord(validEnShort, in: .english),
                trailingBoundaryReason: .space
            )
            #expect(ctx.previousShortHealCandidate == nil, "'\(validEnShort)' must not be a heal candidate")
        }

        // Non-space boundary (e.g. newline) or 3+ character tokens must NOT be short-heal candidates.
        ctx.clear()
        ctx.record(
            text: "yt",
            entries: ytEntries,
            language: .english,
            wasValidInLanguage: false,
            trailingBoundaryReason: .newline
        )
        #expect(ctx.previousShortHealCandidate == nil)

        ctx.clear()
        ctx.record(
            text: "xyz",
            entries: makeEntries(usKeys: "xyz", activeLanguage: .english),
            language: .english,
            wasValidInLanguage: false,
            trailingBoundaryReason: .space
        )
        #expect(ctx.previousShortHealCandidate == nil)
    }
}
