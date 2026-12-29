import Foundation

/// Configurable aggressiveness for automatic language detection.
public enum DetectionSensitivity: String, CaseIterable, Codable, Identifiable, Sendable {
    case conservative
    case balanced
    case aggressive

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .conservative: return "Conservative (Fewest False Positives)"
        case .balanced: return "Balanced (Recommended)"
        case .aggressive: return "Aggressive (Faster Switching)"
        }
    }

    /// Required score lead over the current layout when both layouts look structurally plausible.
    public var confidenceMargin: Double {
        switch self {
        case .conservative: return 1.40
        case .balanced: return 0.95
        case .aggressive: return 0.65
        }
    }

    /// Minimum n-gram score required to auto-switch on a non-dictionary word.
    public var minimumNGramScore: Double {
        switch self {
        case .conservative: return -0.90
        case .balanced: return -1.15
        case .aggressive: return -1.40
        }
    }
}

/// Configuration for `LanguageDetector`.
public struct DetectionConfig: Equatable, Sendable {
    public var minimumWordLength: Int
    public var sensitivity: DetectionSensitivity
    public var useOnDeviceAI: Bool
    public var enableTypoShield: Bool
    public var requireDictionaryMatch: Bool

    public init(
        minimumWordLength: Int = 3,
        sensitivity: DetectionSensitivity = .balanced,
        useOnDeviceAI: Bool = true,
        enableTypoShield: Bool = true,
        requireDictionaryMatch: Bool = false
    ) {
        self.minimumWordLength = max(2, minimumWordLength)
        self.sensitivity = sensitivity
        self.useOnDeviceAI = useOnDeviceAI
        self.enableTypoShield = enableTypoShield
        self.requireDictionaryMatch = requireDictionaryMatch
    }
}

/// Per-language evaluation details produced for a committed word.
public struct CandidateScore: Equatable, Sendable {
    public let language: SupportedLanguage
    public let projectedText: String
    public let cleanedWord: String
    /// Exact text to inject if this candidate wins (e.g., `"привет,"` for `ghbdtn,`, preserving
    /// original trailing punctuation rather than converting `,` into Russian `б`).
    public let resolvedReplacementText: String
    public let score: Double
    public let isDictionaryMatch: Bool
    public let isSystemDictionaryMatch: Bool
    public let isTypoProtected: Bool
    public let mlConfidence: Double
    public let isStructurallyValid: Bool
    public let strippedPunctuation: Bool
    public let isAmbiguousTrailingPunctuation: Bool
    public let note: String?

    public init(
        language: SupportedLanguage,
        projectedText: String,
        cleanedWord: String,
        resolvedReplacementText: String? = nil,
        score: Double,
        isDictionaryMatch: Bool,
        isSystemDictionaryMatch: Bool = false,
        isTypoProtected: Bool = false,
        mlConfidence: Double = 0.0,
        isStructurallyValid: Bool,
        strippedPunctuation: Bool,
        isAmbiguousTrailingPunctuation: Bool = false,
        note: String? = nil
    ) {
        self.language = language
        self.projectedText = projectedText
        self.cleanedWord = cleanedWord
        self.resolvedReplacementText = resolvedReplacementText ?? projectedText
        self.score = score
        self.isDictionaryMatch = isDictionaryMatch
        self.isSystemDictionaryMatch = isSystemDictionaryMatch
        self.isTypoProtected = isTypoProtected
        self.mlConfidence = mlConfidence
        self.isStructurallyValid = isStructurallyValid
        self.strippedPunctuation = strippedPunctuation
        self.isAmbiguousTrailingPunctuation = isAmbiguousTrailingPunctuation
        self.note = note
    }

    /// True if recognized by either the curated offline lexicon or the macOS full system dictionary.
    public var isAnyDictionaryMatch: Bool {
        isDictionaryMatch || isSystemDictionaryMatch
    }
}

/// Decision emitted by `LanguageDetector`.
public enum DetectionAction: Equatable, Sendable {
    case switchTo(SupportedLanguage)
    case keepCurrent(reason: String)
}

/// Full diagnostic output of a language detection evaluation.
public struct DetectionDecision: Equatable, Sendable {
    public let action: DetectionAction
    public let sourceLanguage: SupportedLanguage?
    public let originalText: String
    public let winningCandidate: CandidateScore?
    public let candidates: [CandidateScore]
    public let evaluationTimeMs: Double

    public init(
        action: DetectionAction,
        sourceLanguage: SupportedLanguage?,
        originalText: String,
        winningCandidate: CandidateScore?,
        candidates: [CandidateScore],
        evaluationTimeMs: Double = 0.0
    ) {
        self.action = action
        self.sourceLanguage = sourceLanguage
        self.originalText = originalText
        self.winningCandidate = winningCandidate
        self.candidates = candidates
        self.evaluationTimeMs = evaluationTimeMs
    }

    public var targetLanguage: SupportedLanguage? {
        if case .switchTo(let lang) = action { return lang }
        return nil
    }
}

/// State-of-the-art offline hybrid language detector for EN / RU / HE keystroke sequences.
/// Fuses:
/// 1. Hard script & morphological validity filters (Hebrew sofit placement, Russian illegal starts, punctuation)
/// 2. Edge-case guards (URLs, domains, file extensions, acronyms, laughter/mash, code tokens, camelCase)
/// 3. Curated offline lexicons + full macOS system dictionaries (`NSSpellChecker`) + `NLEmbedding`
/// 4. Smoothed character bigram/trigram log-likelihoods + Apple `NLLanguageRecognizer` neural ML
/// 5. Distance-1 Typo Shield + contextual sentence momentum + adaptive user learning
public struct LanguageDetector: Sendable {
    private let ngramScorer: NGramScorer
    private let oracle: any LinguisticOracle

    public init(
        ngramScorer: NGramScorer = .shared,
        oracle: any LinguisticOracle = NullLinguisticOracle()
    ) {
        self.ngramScorer = ngramScorer
        self.oracle = oracle
    }

    public func evaluate(
        committedWord: CommittedWord,
        currentLanguage: SupportedLanguage?,
        candidateLanguages: [SupportedLanguage],
        mapper: KeycodeLayoutMapper,
        config: DetectionConfig = DetectionConfig(),
        ignoredWords: Set<String> = [],
        learnedSwitchRules: [String: SupportedLanguage] = [:],
        context: TypingContextTracker = TypingContextTracker(),
        adaptivePatterns: AdaptivePatternSnapshot = .empty
    ) -> DetectionDecision {
        let startTime = CFAbsoluteTimeGetCurrent()
        func finish(
            _ action: DetectionAction,
            winning: CandidateScore? = nil,
            candidates: [CandidateScore] = []
        ) -> DetectionDecision {
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
            return DetectionDecision(
                action: action,
                sourceLanguage: currentLanguage,
                originalText: committedWord.text,
                winningCandidate: winning,
                candidates: candidates,
                evaluationTimeMs: elapsedMs
            )
        }

        let original = committedWord.text
        let lowerOriginal = original.lowercased()
        let normalizedStem = AdaptiveLearningStore.normalizeStem(lowerOriginal)
        let candidatesPool = candidateLanguages.isEmpty ? SupportedLanguage.allCases : candidateLanguages

        // 1. Respect session & permanently learned never-switch words, punctuation stems, and adaptive patterns.
        if ignoredWords.contains(lowerOriginal)
            || (!normalizedStem.isEmpty && ignoredWords.contains(normalizedStem))
            || adaptivePatterns.isProtectedToken(lowerOriginal) {
            return finish(.keepCurrent(reason: "Whitelisted / ignored word"))
        }

        guard committedWord.reason.triggersAutoDetection else {
            return finish(.keepCurrent(reason: "Boundary '\(committedWord.reason.rawValue)' does not trigger auto-switch"))
        }

        // 2. Check adaptive user-learned forced switch rules (e.g., user manually converted this token 2+ times).
        if let learnedTarget = learnedSwitchRules[lowerOriginal],
           learnedTarget != currentLanguage,
           candidatesPool.contains(learnedTarget) {
            let projected = mapper.project(committedWord.entries, to: learnedTarget)
            let winner = CandidateScore(
                language: learnedTarget,
                projectedText: projected,
                cleanedWord: projected,
                score: 5.0,
                isDictionaryMatch: true,
                isStructurallyValid: true,
                strippedPunctuation: false,
                note: "Learned user rule"
            )
            return finish(.switchTo(learnedTarget), winning: winner, candidates: [winner])
        }

        // 2b. Generic Rule C — Cross-Script Alphanumeric & Domain Recovery (non-Latin -> EN):
        // Recover mistyped Latin domains (`тфыюдфт` -> `nas.lan`) and alphanumeric identifiers
        // (`йцут4` -> `qwen4`, `пзе4` -> `gpt4`, `л8ы` -> `k8s`, `фкь64` -> `arm64`) BEFORE nonProseSkipReason rejects digits/dots.
        if let curLang = currentLanguage,
           (curLang == .russian || curLang == .ukrainian || curLang == .hebrew || curLang == .arabic),
           candidatesPool.contains(.english),
           !LanguageLexicons.contains(lowerOriginal, in: curLang) {
            let enProjected = mapper.project(committedWord.entries, to: .english)
            let nonLatinLetterCount = original.filter { isLetter($0, in: curLang) }.count

            // 1. Cross-script domain recovery (`host.ext`).
            if nonLatinLetterCount > 0,
               isCleanLatinDomainToken(enProjected, adaptivePatterns: adaptivePatterns) {
                let winner = CandidateScore(
                    language: .english,
                    projectedText: enProjected,
                    cleanedWord: enProjected,
                    resolvedReplacementText: enProjected,
                    score: 4.5,
                    isDictionaryMatch: true,
                    isStructurallyValid: true,
                    strippedPunctuation: false,
                    note: "Cross-script domain recovery"
                )
                return finish(.switchTo(.english), winning: winner, candidates: [winner])
            }

            // 2. A digit alone is weak evidence: even `дом2` projects to an ASCII identifier (`ljv2`).
            let originalHasAsciiDigit = original.unicodeScalars.contains { $0.value >= 0x30 && $0.value <= 0x39 }
            if nonLatinLetterCount >= 2 && originalHasAsciiDigit,
               enProjected.count >= config.minimumWordLength,
               isKnownEnglishIdentifier(enProjected) {
                let winner = CandidateScore(
                    language: .english,
                    projectedText: enProjected,
                    cleanedWord: enProjected,
                    resolvedReplacementText: enProjected,
                    score: 4.5,
                    isDictionaryMatch: true,
                    isStructurallyValid: true,
                    strippedPunctuation: false,
                    note: "Cross-script alphanumeric recovery"
                )
                return finish(.switchTo(.english), winning: winner, candidates: [winner])
            }
        }

        // 3. Skip non-prose tokens: URLs, file names, emails, acronyms, laughter/mash, code identifiers.
        if let skipReason = nonProseSkipReason(
            entries: committedWord.entries,
            originalText: original,
            currentLanguage: currentLanguage,
            adaptivePatterns: adaptivePatterns
        ) {
            return finish(.keepCurrent(reason: skipReason))
        }

        // 3b. Ultra-fast sticky path (~0.01ms): if the word is already a valid curated-lexicon or
        // DevOps-whitelist word in the active layout, return immediately without invoking
        // NSSpellChecker or NLLanguageRecognizer on competing languages.
        if let activeLang = currentLanguage, candidatesPool.contains(activeLang) {
            let (cleanedCurrent, strippedCurrent) = stripEdgeSentencePunctuation(original, for: activeLang)
            if !cleanedCurrent.isEmpty,
               structuralRejectionReason(cleaned: cleanedCurrent, language: activeLang) == nil,
               LanguageLexicons.contains(cleanedCurrent.lowercased(), in: activeLang) {
                let fastCandidate = CandidateScore(
                    language: activeLang,
                    projectedText: original,
                    cleanedWord: cleanedCurrent,
                    score: 3.0,
                    isDictionaryMatch: true,
                    isStructurallyValid: true,
                    strippedPunctuation: strippedCurrent,
                    note: "Fast curated match"
                )
                return finish(
                    .keepCurrent(reason: "Valid \(activeLang.badge) dictionary word"),
                    winning: fastCandidate,
                    candidates: [fastCandidate]
                )
            }
        }

        // 4. Project physical keycodes simultaneously into all enabled candidate languages & score.
        // Typo Shield (`NSSpellChecker.guesses`) is intentionally deferred until Step 10 so it
        // runs ONLY right before a non-dictionary auto-switch.
        let activeOracle: any LinguisticOracle = config.useOnDeviceAI ? oracle : NullLinguisticOracle()
        let projections = mapper.projectAll(committedWord.entries, languages: candidatesPool)

        let scored = candidatesPool.map { lang -> CandidateScore in
            let projected = projections[lang] ?? ""
            let recentWords = context.recentWords(for: lang)
            return scoreCandidate(
                entries: committedWord.entries,
                originalText: original,
                projected: projected,
                language: lang,
                recentContext: recentWords,
                previousAmbiguousEntries: context.previousAmbiguousEntries,
                mapper: mapper,
                oracle: activeOracle,
                checkTypoShield: false,
                adaptivePatterns: adaptivePatterns
            )
        }

        let sorted = scored.sorted { $0.score > $1.score }
        guard let best = sorted.first else {
            return finish(.keepCurrent(reason: "No candidate layouts available"), candidates: scored)
        }

        let currentCandidate = currentLanguage.flatMap { lang in
            scored.first(where: { $0.language == lang })
        }

        // 5. Sticky current-language rule: never switch away from a valid dictionary word (curated OR macOS 100K+ system dict).
        if let current = currentCandidate, current.isStructurallyValid && current.isAnyDictionaryMatch {
            return finish(
                .keepCurrent(reason: "Valid \(current.language.badge) dictionary word"),
                winning: current,
                candidates: scored
            )
        }

        // 6. If the best candidate is already the active layout, stay put.
        if best.language == currentLanguage {
            return finish(
                .keepCurrent(reason: "Matches active layout (\(best.language.badge))"),
                winning: best,
                candidates: scored
            )
        }

        // 7. Best candidate must itself be structurally valid and meet minimum length.
        guard best.isStructurallyValid else {
            return finish(.keepCurrent(reason: "No structurally valid candidate"), candidates: scored)
        }

        // 7b. Ambiguous trailing punctuation guard (e.g., EN `levf.` -> RU `думаю` vs `дума.`):
        // When BOTH the full mapped word and the punctuation-preserved stem are valid words, leave it
        // alone for manual conversion rather than guessing wrong!
        if best.isAmbiguousTrailingPunctuation {
            return finish(
                .keepCurrent(reason: "Ambiguous trailing punctuation (\(best.projectedText) vs \(best.resolvedReplacementText))"),
                winning: best,
                candidates: scored
            )
        }

        let effectiveLength = best.cleanedWord.count
        let allowsTwoCharDictHit = effectiveLength == 2
            && config.minimumWordLength <= 2
            && best.isAnyDictionaryMatch
            && !(currentCandidate?.isStructurallyValid ?? false)

        if effectiveLength < config.minimumWordLength && !allowsTwoCharDictHit {
            return finish(
                .keepCurrent(reason: "Too short (\(effectiveLength) < \(config.minimumWordLength))"),
                winning: best,
                candidates: scored
            )
        }

        // 8. For non-dictionary candidates, enforce Search/URL field guard, length >= 3, and solid score.
        if config.requireDictionaryMatch && !best.isAnyDictionaryMatch {
            return finish(
                .keepCurrent(reason: "Search/URL field requires dictionary match"),
                winning: best,
                candidates: scored
            )
        }

        if !best.isAnyDictionaryMatch {
            if effectiveLength < 3 {
                return finish(.keepCurrent(reason: "Short non-dictionary token"), winning: best, candidates: scored)
            }
            if best.score < config.sensitivity.minimumNGramScore {
                return finish(.keepCurrent(reason: "Below confidence threshold"), winning: best, candidates: scored)
            }
        }

        // 9. Compare best candidate against current active layout (incorporating contextual inertia & adaptive patterns).
        // Generic Rule D (Adaptive App Shield): after 2+ recent false positives in this app, require a dictionary match.
        if adaptivePatterns.extraConfidenceMargin >= 0.35 && !best.isAnyDictionaryMatch {
            return finish(
                .keepCurrent(reason: "Adaptive app shield requires dictionary match"),
                winning: best,
                candidates: scored
            )
        }

        if let current = currentCandidate {
            if !current.isStructurallyValid {
                // Generic Rule A — Dual-Role Punctuation Symmetry:
                // Never blindly switch a token containing non-letter ASCII punctuation (e.g., `nas.lna`, `.en`, `.env`, `let;s`, `yes,s`)
                // unless the winning projection is an actual dictionary match (e.g., `.vjh` -> `юмор`, `ctccb.` -> `сессию`, `ghbdtn,` -> `привет,`).
                if !original.allSatisfy(\.isLetter) && !best.isAnyDictionaryMatch {
                    return finish(
                        .keepCurrent(reason: "Punctuation token requires dictionary match"),
                        winning: best,
                        candidates: scored
                    )
                }
                return finish(.switchTo(best.language), winning: best, candidates: scored)
            }

            // Generic Rule B — Short Pronounceable Word Protection (e.g., `"tim,"` on EN vs obscure RU `"ешь"`):
            // Protect pronounceable <=3-letter tokens in the active language against non-curated switches.
            var shortWordMarginBump = 0.0
            if current.cleanedWord.count <= 3,
               containsVowel(current.cleanedWord.lowercased(), in: current.language),
               !best.isDictionaryMatch {
                if current.strippedPunctuation {
                    return finish(
                        .keepCurrent(reason: "Short pronounceable word with punctuation requires curated match"),
                        winning: best,
                        candidates: scored
                    )
                }
                shortWordMarginBump = 0.65
            }

            // Gentle inertia: when the user just typed 2+ consecutive valid words in the current language,
            // require a slightly higher margin for non-dictionary switches (protects proper nouns mid-sentence).
            let streak = context.consecutiveValidStreak(in: current.language)
            let inertiaBump = (streak >= 2 && !best.isAnyDictionaryMatch) ? 0.35 : 0.0
            let requiredMargin = config.sensitivity.confidenceMargin
                + inertiaBump
                + shortWordMarginBump
                + adaptivePatterns.extraConfidenceMargin

            let margin = best.score - current.score
            if margin >= requiredMargin {
                // 10. Lazy Typo Shield: ONLY invoked right before switching to a non-dictionary candidate
                // after all length, score, and confidence margin checks have already passed.
                if config.useOnDeviceAI && config.enableTypoShield,
                   current.isStructurallyValid,
                   !current.isAnyDictionaryMatch,
                   !best.isAnyDictionaryMatch {
                    let typoAssessment = activeOracle.assess(
                        word: current.cleanedWord.lowercased(),
                        language: current.language,
                        recentContext: context.recentWords(for: current.language),
                        checkTypoShield: true
                    )
                    if typoAssessment.isCloseTypoInLanguage {
                        let protectedCurrent = CandidateScore(
                            language: current.language,
                            projectedText: current.projectedText,
                            cleanedWord: current.cleanedWord,
                            resolvedReplacementText: current.resolvedReplacementText,
                            score: current.score,
                            isDictionaryMatch: current.isDictionaryMatch,
                            isSystemDictionaryMatch: current.isSystemDictionaryMatch,
                            isTypoProtected: true,
                            mlConfidence: current.mlConfidence,
                            isStructurallyValid: current.isStructurallyValid,
                            strippedPunctuation: current.strippedPunctuation,
                            isAmbiguousTrailingPunctuation: current.isAmbiguousTrailingPunctuation,
                            note: "Close typo (protected)"
                        )
                        let updatedScored = scored.map {
                            $0.language == current.language ? protectedCurrent : $0
                        }
                        return finish(
                            .keepCurrent(reason: "Typo shield: close typo in \(current.language.badge)"),
                            winning: protectedCurrent,
                            candidates: updatedScored
                        )
                    }
                }
                return finish(.switchTo(best.language), winning: best, candidates: scored)
            } else {
                return finish(
                    .keepCurrent(reason: "Margin too small (\(String(format: "%.2f", margin)) < \(String(format: "%.2f", requiredMargin)))"),
                    winning: best,
                    candidates: scored
                )
            }
        }

        // If current layout is unknown/unsupported (none of EN/RU/HE), switch only on strong evidence.
        if best.isAnyDictionaryMatch || best.score >= config.sensitivity.minimumNGramScore + 0.5 {
            return finish(.switchTo(best.language), winning: best, candidates: scored)
        }

        return finish(.keepCurrent(reason: "Insufficient evidence"), winning: best, candidates: scored)
    }

    /// Picks the best target language for manual "Convert Last Word" conversion.
    /// Prefers the highest-scoring valid *other* language, falling back to cyclic next language.
    public func suggestManualTargetLanguage(
        entries: [KeystrokeEntry],
        currentLanguage: SupportedLanguage?,
        candidateLanguages: [SupportedLanguage],
        mapper: KeycodeLayoutMapper
    ) -> SupportedLanguage? {
        let pool = candidateLanguages.isEmpty ? SupportedLanguage.allCases : candidateLanguages
        let otherLanguages = pool.filter { $0 != currentLanguage }
        guard !otherLanguages.isEmpty else {
            return SupportedLanguage.nextLanguage(after: currentLanguage, in: pool)
        }

        let originalText = entries.map(\.character).joined()
        let projections = mapper.projectAll(entries, languages: otherLanguages)
        let scoredOthers = otherLanguages
            .map {
                scoreCandidate(
                    entries: entries,
                    originalText: originalText,
                    projected: projections[$0] ?? "",
                    language: $0,
                    recentContext: [],
                    previousAmbiguousEntries: nil,
                    mapper: mapper,
                    oracle: oracle,
                    checkTypoShield: false,
                    adaptivePatterns: .empty
                )
            }
            .sorted { $0.score > $1.score }

        if let best = scoredOthers.first, best.isStructurallyValid {
            return best.language
        }

        // Cross-script domain/alphanumeric shortcut for manual convert (e.g., `тфыюдфт` -> `nas.lan`, `йцут4` -> `qwen4`).
        if otherLanguages.contains(.english), let enProj = projections[.english],
           isCleanLatinDomainToken(enProj, adaptivePatterns: .empty) || isCleanLatinAlphanumericIdentifier(enProj) {
            return .english
        }

        // Stem-aware fallback: evaluate letter-only stems when tokens contain digits or internal dots.
        let scoredStems = otherLanguages
            .compactMap { lang -> CandidateScore? in
                let projected = projections[lang] ?? ""
                let lettersOnly = String(projected.filter(\.isLetter))
                guard !lettersOnly.isEmpty else { return nil }
                return evaluateSingleProjection(
                    projected: lettersOnly,
                    language: lang,
                    recentContext: [],
                    previousAmbiguousEntries: nil,
                    mapper: mapper,
                    oracle: oracle,
                    checkTypoShield: false,
                    adaptivePatterns: .empty
                )
            }
            .sorted { $0.score > $1.score }

        if let bestStem = scoredStems.first, bestStem.isStructurallyValid {
            return bestStem.language
        }

        return SupportedLanguage.nextLanguage(after: currentLanguage, in: pool)
    }

    // MARK: - Candidate Scoring

    private func scoreCandidate(
        entries: [KeystrokeEntry],
        originalText: String,
        projected: String,
        language: SupportedLanguage,
        recentContext: [String],
        previousAmbiguousEntries: [KeystrokeEntry]?,
        mapper: KeycodeLayoutMapper,
        oracle: any LinguisticOracle,
        checkTypoShield: Bool,
        adaptivePatterns: AdaptivePatternSnapshot
    ) -> CandidateScore {
        let baseScore = evaluateSingleProjection(
            projected: projected,
            language: language,
            recentContext: recentContext,
            previousAmbiguousEntries: previousAmbiguousEntries,
            mapper: mapper,
            oracle: oracle,
            checkTypoShield: checkTypoShield,
            adaptivePatterns: adaptivePatterns
        )

        // Trailing punctuation preservation & ambiguity guard:
        // On Russian/Hebrew layouts, EN punctuation keys (`.`, `,`, `;`, `:`, `'`) map to letters (`ю`, `б`, `ж`, `э`, `ת`, `ץ`, `ף`).
        // Example 1 (`ghbdtn,` on EN -> RU): full projection `приветб` is NOT a word, while stem `привет` IS -> resolve as `"привет,"`!
        // Example 2 (`levf.` on EN -> RU): full projection `думаю` IS a word AND stem `дума` IS ALSO a word -> genuinely ambiguous!
        let dualRoleTrailingPunct: Set<Character> = [",", ".", ";", ":", "'"]
        if entries.count >= 4,
           let lastOriginalChar = originalText.last,
           dualRoleTrailingPunct.contains(lastOriginalChar),
           let lastProjectedChar = projected.last,
           isLetter(lastProjectedChar, in: language) {
            let stemEntries = Array(entries.dropLast())
            let stemProjected = mapper.project(stemEntries, to: language)
            let stemScore = evaluateSingleProjection(
                projected: stemProjected,
                language: language,
                recentContext: recentContext,
                previousAmbiguousEntries: previousAmbiguousEntries,
                mapper: mapper,
                oracle: oracle,
                checkTypoShield: false,
                adaptivePatterns: adaptivePatterns
            )

            let fullIsWord = baseScore.isStructurallyValid && baseScore.isAnyDictionaryMatch
            let stemIsWord = stemScore.isStructurallyValid && stemScore.isAnyDictionaryMatch

            if fullIsWord && stemIsWord {
                // Both `думаю` and `дума.` are valid words -> flag as ambiguous so auto-switch stays safe.
                return CandidateScore(
                    language: language,
                    projectedText: baseScore.projectedText,
                    cleanedWord: baseScore.cleanedWord,
                    resolvedReplacementText: stemProjected + String(lastOriginalChar),
                    score: baseScore.score,
                    isDictionaryMatch: baseScore.isDictionaryMatch,
                    isSystemDictionaryMatch: baseScore.isSystemDictionaryMatch,
                    isTypoProtected: baseScore.isTypoProtected,
                    mlConfidence: baseScore.mlConfidence,
                    isStructurallyValid: baseScore.isStructurallyValid,
                    strippedPunctuation: true,
                    isAmbiguousTrailingPunctuation: true,
                    note: "Ambiguous trailing '\(lastOriginalChar)'"
                )
            } else if stemIsWord && !fullIsWord {
                // Stem is a real word (`привет`), full (`приветб`) is not -> preserve trailing punctuation (`привет,`)!
                return CandidateScore(
                    language: language,
                    projectedText: stemProjected + String(lastOriginalChar),
                    cleanedWord: stemScore.cleanedWord,
                    resolvedReplacementText: stemProjected + String(lastOriginalChar),
                    score: stemScore.score,
                    isDictionaryMatch: stemScore.isDictionaryMatch,
                    isSystemDictionaryMatch: stemScore.isSystemDictionaryMatch,
                    isTypoProtected: stemScore.isTypoProtected,
                    mlConfidence: stemScore.mlConfidence,
                    isStructurallyValid: true,
                    strippedPunctuation: true,
                    isAmbiguousTrailingPunctuation: false,
                    note: "Preserved trailing '\(lastOriginalChar)'"
                )
            }
        }

        return baseScore
    }

    private func evaluateSingleProjection(
        projected: String,
        language: SupportedLanguage,
        recentContext: [String],
        previousAmbiguousEntries: [KeystrokeEntry]?,
        mapper: KeycodeLayoutMapper,
        oracle: any LinguisticOracle,
        checkTypoShield: Bool,
        adaptivePatterns: AdaptivePatternSnapshot
    ) -> CandidateScore {
        let (cleaned, stripped) = stripEdgeSentencePunctuation(projected, for: language)
        guard !cleaned.isEmpty else {
            return CandidateScore(
                language: language,
                projectedText: projected,
                cleanedWord: "",
                score: -10.0,
                isDictionaryMatch: false,
                isStructurallyValid: false,
                strippedPunctuation: stripped,
                note: "Empty after cleanup"
            )
        }

        // Layer 1: Hard script & structural validity check.
        if let rejection = structuralRejectionReason(cleaned: cleaned, language: language) {
            return CandidateScore(
                language: language,
                projectedText: projected,
                cleanedWord: cleaned,
                score: -8.0,
                isDictionaryMatch: false,
                isStructurallyValid: false,
                strippedPunctuation: stripped,
                note: rejection
            )
        }

        let lower = cleaned.lowercased()
        let isCuratedDict = LanguageLexicons.contains(lower, in: language)
        var score = ngramScorer.score(lower, for: language)

        // Layer 2 & 3: Curated offline lexicon boost (skips AppleSpell/ML completely on curated hits)
        // vs. On-device Apple intelligence (macOS 100K+ NSSpellChecker + NLEmbedding + NLLanguageRecognizer).
        let assessment: OracleAssessment
        if isCuratedDict {
            score += 2.85
            assessment = .empty
        } else {
            assessment = oracle.assess(
                word: lower,
                language: language,
                recentContext: recentContext,
                checkTypoShield: checkTypoShield
            )

            if assessment.isKnownSystemWord {
                score += 1.95
            }

            if assessment.mlLanguageConfidence >= 0.55 {
                score += assessment.mlLanguageConfidence * 0.70
            }
        }

        // Layer 4: Two-word contextual continuity (if previous word was ambiguous, e.g. 2-letter `jy` -> `он`
        // or `kt` -> `לא`, and also forms a real word in this candidate language, boost confidence).
        if let prevEntries = previousAmbiguousEntries, !prevEntries.isEmpty {
            let prevProjected = mapper.project(prevEntries, to: language)
            let (prevCleaned, _) = stripEdgeSentencePunctuation(prevProjected, for: language)
            if prevCleaned.count >= 2,
               structuralRejectionReason(cleaned: prevCleaned, language: language) == nil,
               LanguageLexicons.contains(prevCleaned.lowercased(), in: language) {
                score += 0.85
            }
        }

        // Soft linguistic penalties.
        score += softLinguisticAdjustment(
            lower: lower,
            language: language,
            isDictionaryMatch: isCuratedDict || assessment.isKnownSystemWord
        )

        // Generic Rule D — Online adaptive character trigram bias.
        score += adaptivePatterns.trigramScoreAdjustment(for: lower, language: language)

        // Slight preference for candidates that didn't discard trailing punctuation.
        if stripped && !isCuratedDict && !assessment.isKnownSystemWord {
            score -= 0.45
        }

        let note: String?
        if isCuratedDict {
            note = "Curated dictionary"
        } else if assessment.isKnownSystemWord {
            note = "macOS system dictionary"
        } else if assessment.isCloseTypoInLanguage {
            note = "Close typo (protected)"
        } else if assessment.mlLanguageConfidence >= 0.65 {
            note = "Apple ML corroborated"
        } else {
            note = nil
        }

        return CandidateScore(
            language: language,
            projectedText: projected,
            cleanedWord: cleaned,
            score: score,
            isDictionaryMatch: isCuratedDict,
            isSystemDictionaryMatch: assessment.isKnownSystemWord,
            isTypoProtected: assessment.isCloseTypoInLanguage,
            mlConfidence: assessment.mlLanguageConfidence,
            isStructurallyValid: true,
            strippedPunctuation: stripped,
            note: note
        )
    }

    // MARK: - Structural & Edge-Case Guards

    /// Strips legitimate trailing sentence punctuation (and leading quotes) per language alphabet.
    private func stripEdgeSentencePunctuation(_ text: String, for language: SupportedLanguage) -> (String, Bool) {
        var chars = Array(text)
        var stripped = false

        let trailingPunct: Set<Character> = [".", ",", ";", ":", "!", "?", "\"", "'", ")", "]", "»"]
        while let last = chars.last, trailingPunct.contains(last), !isLetter(last, in: language) {
            chars.removeLast()
            stripped = true
        }

        let leadingPunct: Set<Character> = ["\"", "(", "«"]
        while let first = chars.first, leadingPunct.contains(first), !isLetter(first, in: language) {
            chars.removeFirst()
            stripped = true
        }

        return (String(chars), stripped)
    }

    private func structuralRejectionReason(cleaned: String, language: SupportedLanguage) -> String? {
        let chars = Array(cleaned)
        let lowerChars = Array(cleaned.lowercased())

        var apostropheCount = 0
        for (idx, ch) in lowerChars.enumerated() {
            if isLetter(ch, in: language) {
                continue
            }
            if language == .english && ch == "'" && idx > 0 && idx < lowerChars.count - 1 {
                apostropheCount += 1
                if apostropheCount <= 1 { continue }
            }
            if ch == "-" && idx > 0 && idx < lowerChars.count - 1 {
                continue
            }
            return "Non-\(language.badge) character '\(ch)'"
        }

        switch language {
        case .hebrew:
            let sofitLetters: Set<Character> = ["ך", "ם", "ן", "ף", "ץ"]
            for (idx, ch) in chars.enumerated() where idx < chars.count - 1 {
                if sofitLetters.contains(ch) {
                    return "Mid-word Hebrew sofit '\(ch)'"
                }
            }
            return nil

        case .russian:
            if let first = lowerChars.first, first == "ъ" || first == "ь" {
                return "Illegal Russian initial '\(first)'"
            }
            if let last = lowerChars.last, last == "ъ" {
                return "Illegal Russian final 'ъ'"
            }
            return nil

        case .ukrainian:
            if let first = lowerChars.first, first == "ь" {
                return "Illegal Ukrainian initial 'ь'"
            }
            return nil

        case .english, .arabic, .german, .french, .spanish, .polish:
            return nil
        }
    }

    private func softLinguisticAdjustment(
        lower: String,
        language: SupportedLanguage,
        isDictionaryMatch: Bool
    ) -> Double {
        var adjustment = 0.0
        let chars = Array(lower)

        switch language {
        case .english:
            if !isDictionaryMatch && chars.count >= 4 {
                let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]
                if !chars.contains(where: { vowels.contains($0) }) {
                    adjustment -= 1.65
                }
            }

        case .russian:
            if !isDictionaryMatch {
                if chars.count >= 4 {
                    let vowels: Set<Character> = ["а", "е", "ё", "и", "о", "у", "ы", "э", "ю", "я"]
                    if !chars.contains(where: { vowels.contains($0) }) {
                        adjustment -= 1.85
                    }
                }
                if chars.first == "ы" {
                    adjustment -= 1.25
                }
            }

        case .ukrainian:
            if !isDictionaryMatch && chars.count >= 4 {
                let vowels: Set<Character> = ["а", "е", "є", "и", "і", "ї", "о", "у", "ю", "я"]
                if !chars.contains(where: { vowels.contains($0) }) {
                    adjustment -= 1.85
                }
            }

        case .hebrew:
            if !isDictionaryMatch, let last = chars.last {
                let nonFinalCounterparts: Set<Character> = ["כ", "מ", "נ", "פ", "צ"]
                if nonFinalCounterparts.contains(last) {
                    adjustment -= 0.95
                }
            }

        case .arabic, .german, .french, .spanish, .polish:
            break
        }

        return adjustment
    }

    private func isLetter(_ ch: Character, in language: SupportedLanguage) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else {
            return false
        }
        let v = scalar.value
        switch language {
        case .english:
            return (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
        case .russian:
            // Cyrillic А-Я, а-я, Ё (0x0401), ё (0x0451)
            return (v >= 0x0410 && v <= 0x044F) || v == 0x0401 || v == 0x0451
        case .ukrainian:
            // Cyrillic minus ъ/ы/э/ё plus Ukrainian і/ї/є/ґ (and uppercase forms)
            let ukrainianExtras: Set<UInt32> = [0x0404, 0x0454, 0x0406, 0x0456, 0x0407, 0x0457, 0x0490, 0x0491]
            let russianOnly: Set<UInt32> = [0x042A, 0x044A, 0x042B, 0x044B, 0x042D, 0x044D, 0x0401, 0x0451]
            if russianOnly.contains(v) { return false }
            return (v >= 0x0410 && v <= 0x044F) || ukrainianExtras.contains(v)
        case .hebrew:
            return v >= 0x05D0 && v <= 0x05EA
        case .arabic:
            return (v >= 0x0621 && v <= 0x064A) || v == 0x0671 || v == 0x06CC
        case .german, .french, .spanish, .polish:
            return ch.isLetter && (v < 0x0250) // Basic Latin + Latin-1 Supplement + Latin Extended-A
        }
    }

    private func containsVowel(_ lower: String, in language: SupportedLanguage) -> Bool {
        switch language {
        case .english, .german, .french, .spanish, .polish:
            let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y", "ä", "ö", "ü", "é", "è", "ê", "à", "á", "í", "ó", "ú", "ą", "ę"]
            return lower.contains { vowels.contains($0) }
        case .russian:
            let vowels: Set<Character> = ["а", "е", "ё", "и", "о", "у", "ы", "э", "ю", "я"]
            return lower.contains { vowels.contains($0) }
        case .ukrainian:
            let vowels: Set<Character> = ["а", "е", "є", "и", "і", "ї", "о", "у", "ю", "я"]
            return lower.contains { vowels.contains($0) }
        case .hebrew:
            let matres: Set<Character> = ["א", "ה", "ו", "י"]
            return lower.contains { matres.contains($0) }
        case .arabic:
            let matres: Set<Character> = ["ا", "و", "ي", "ى", "أ", "إ", "آ"]
            return lower.contains { matres.contains($0) }
        }
    }

    private func isCleanLatinDomainToken(_ text: String, adaptivePatterns: AdaptivePatternSnapshot) -> Bool {
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return false }
        guard let dotIdx = text.lastIndex(of: "."),
              dotIdx > text.startIndex,
              text.index(after: dotIdx) < text.endIndex else {
            return false
        }
        let host = String(text[..<dotIdx])
        let ext = String(text[text.index(after: dotIdx)...]).lowercased()

        guard Self.knownDomainsAndExtensions.contains(ext)
                || adaptivePatterns.learnedProtectedSuffixes.contains(ext) else {
            return false
        }

        var asciiLetterCount = 0
        for ch in host {
            if isLetter(ch, in: .english) {
                asciiLetterCount += 1
            } else if ch.isASCII && (ch.isNumber || ch == "-") {
                continue
            } else {
                return false
            }
        }
        return asciiLetterCount >= 2
    }

    private func isCleanLatinAlphanumericIdentifier(_ text: String) -> Bool {
        guard let first = text.first, isLetter(first, in: .english) else { return false }
        var asciiLetterCount = 0
        var asciiDigitCount = 0
        for ch in text {
            if isLetter(ch, in: .english) {
                asciiLetterCount += 1
            } else if ch.isASCII && ch.isNumber {
                asciiDigitCount += 1
            } else if ch == "." || ch == "_" || ch == "-" {
                continue
            } else {
                return false
            }
        }
        return asciiLetterCount >= 2 && asciiDigitCount >= 1
    }

    /// Automatic recovery requires a known identifier (`k8s`) or a recognized product with a
    /// numeric version (`qwen4`, `gpt-4`). Manual conversion can still handle arbitrary identifiers.
    private func isKnownEnglishIdentifier(_ text: String) -> Bool {
        guard isCleanLatinAlphanumericIdentifier(text) else { return false }
        let lower = text.lowercased()
        if LanguageLexicons.englishTechnicalWhitelist.contains(lower) { return true }

        let stem = String(lower.prefix { $0.isASCII && $0.isLetter })
        guard stem.count >= 3,
              LanguageLexicons.englishTechnicalWhitelist.contains(stem) || LanguageLexicons.brandWords.contains(stem)
        else { return false }
        var version = lower.dropFirst(stem.count)
        if version.first == "-" { version = version.dropFirst() }
        return !version.isEmpty && version.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Comprehensive false-alarm filter for non-prose & DevOps tokens:
    /// URLs, domains, file extensions, paths, emails, mentions, hashtags, CLI flags (`-rf`, `--all`),
    /// `key=value`, `ns::sym`, `kebab-case`, inline backticks, digits, camelCase, Shift-acronyms, and laughter.
    private func nonProseSkipReason(
        entries: [KeystrokeEntry],
        originalText: String,
        currentLanguage: SupportedLanguage?,
        adaptivePatterns: AdaptivePatternSnapshot
    ) -> String? {
        if originalText.contains("@") || originalText.contains("_") || originalText.contains("://")
            || originalText.contains("::") || originalText.contains("->") || originalText.contains("=") {
            return "Technical / DevOps / code token"
        }
        if originalText.hasPrefix("#") || originalText.hasPrefix("$") || originalText.hasPrefix("-")
            || originalText.hasPrefix("`") || originalText.hasSuffix("`") {
            return "CLI flag / variable / inline code"
        }
        if originalText.unicodeScalars.contains(where: { $0.value >= 0x30 && $0.value <= 0x39 }) {
            return "Numeric / alphanumeric token"
        }

        // Domains, file extensions, paths, and DevOps kebab-case identifiers (e.g. `kube-system`, `my-app-prod`).
        if currentLanguage == .english || currentLanguage == nil {
            let lower = originalText.lowercased()
            if lower.hasPrefix("www.") {
                return "Web domain"
            }
            if let dotIndex = lower.lastIndex(of: "."), dotIndex > lower.startIndex {
                let ext = String(lower[lower.index(after: dotIndex)...])
                if Self.knownDomainsAndExtensions.contains(ext)
                    || adaptivePatterns.learnedProtectedSuffixes.contains(ext) {
                    return "Domain or filename (.\(ext))"
                }
            }
            if let slashIdx = lower.firstIndex(of: "/"),
               slashIdx > lower.startIndex,
               lower.index(after: slashIdx) < lower.endIndex {
                return "Path token"
            }
            // Multi-segment kebab-case (`my-service-prod`) or DevOps prefix (`kube-system`, `docker-compose`).
            let hyphenParts = lower.split(separator: "-")
            if hyphenParts.count >= 3 {
                return "kebab-case identifier"
            }
            if hyphenParts.count == 2,
               hyphenParts.contains(where: { LanguageLexicons.englishTechnicalWhitelist.contains(String($0)) || $0 == "kube" || $0 == "prod" || $0 == "staging" }) {
                return "DevOps kebab-case identifier"
            }
        }

        // Skip intentional ALL-CAPS acronyms of 2–5 ASCII letters typed with Shift (NOT CapsLock).
        // (CapsLock-typed mistypes like `GHBDTN` -> `ПРИВЕТ` are still caught!)
        let letters = originalText.filter(\.isLetter)
        if letters.count >= 2 && letters.count <= 5 {
            let allShiftPressed = entries.allSatisfy { $0.modifiers.contains(.shift) }
            let anyCapsLock = entries.contains { $0.modifiers.contains(.capsLock) }
            if allShiftPressed && !anyCapsLock && letters.allSatisfy(\.isUppercase) {
                return "ALL-CAPS acronym"
            }
        }

        // Skip camelCase / PascalCase code identifiers (e.g., `myVarName`, `CGEventTap`).
        if entries.count >= 3 {
            let shiftStates = entries.map { $0.modifiers.contains(.shift) }
            let hasLower = shiftStates.contains(false)
            let hasInternalShift = shiftStates.dropFirst().contains(true)
            if hasLower && hasInternalShift {
                if letters.contains(where: \.isLowercase) && letters.dropFirst().contains(where: \.isUppercase) {
                    return "camelCase identifier"
                }
            }
        }

        // Skip repeated-character keyboard mash or laughter (`aaaa`, `חחחחח`, `hahaha`, `ахаха`).
        if isRepeatedOrLaughter(originalText) {
            return "Repeated characters / laughter"
        }

        return nil
    }

    private func isRepeatedOrLaughter(_ text: String) -> Bool {
        let lower = text.lowercased()
        let chars = Array(lower)
        guard chars.count >= 3 else { return false }

        // 3+ identical consecutive characters (e.g. `aaa`, `חחח`, `ооо`, `zzzz`).
        var run = 1
        for i in 1..<chars.count {
            if chars[i] == chars[i - 1] {
                run += 1
                if run >= 3 { return true }
            } else {
                run = 1
            }
        }

        // Alternating 2-char laughter/interjections of length >= 5 (e.g. `hahaha`, `ahaha`, `ахаха`, `хехех`).
        if chars.count >= 5 {
            let unique = Set(chars)
            if unique.count <= 2 {
                return true
            }
        }

        return false
    }

    private static let knownDomainsAndExtensions: Set<String> = [
        // Top-level domains & generic RFC/local network TLDs
        "com", "org", "net", "io", "dev", "ai", "app", "co", "il", "ru", "uk", "de", "fr", "gov", "edu", "me", "tv", "gg", "xyz",
        "lan", "local", "localhost", "internal", "home", "arpa", "corp", "test", "svc", "cluster",
        // Code & document extensions
        "swift", "ts", "tsx", "js", "jsx", "mjs", "cjs", "py", "rs", "go", "rb", "php", "java", "kt", "cpp", "hpp", "c", "h", "m", "mm",
        "md", "txt", "rtf", "pdf", "doc", "docx", "csv", "tsv", "json", "yaml", "yml", "toml", "xml", "html", "htm", "css", "scss",
        "sh", "zsh", "bash", "sql", "env", "lock", "log", "png", "jpg", "jpeg", "gif", "webp", "svg", "mp4", "mp3", "wav", "zip", "tar", "gz", "dmg", "pkg"
    ]
}
