import Foundation
import AppKit
import NaturalLanguage

/// Signals provided by an on-device linguistic oracle (macOS system dictionaries + Apple ML).
public struct OracleAssessment: Equatable, Sendable {
    /// True if validated by the full macOS system dictionary (`NSSpellChecker`) or neural word embedding (`NLEmbedding`).
    public let isKnownSystemWord: Bool
    /// True if `NSSpellChecker` finds a close 1-edit typo correction for this word in this language.
    public let isCloseTypoInLanguage: Bool
    /// Apple `NLLanguageRecognizer` normalized confidence [0.0, 1.0] for this language (optional).
    public let mlLanguageConfidence: Double

    public static let empty = OracleAssessment(
        isKnownSystemWord: false,
        isCloseTypoInLanguage: false,
        mlLanguageConfidence: 0.0
    )

    public init(
        isKnownSystemWord: Bool,
        isCloseTypoInLanguage: Bool,
        mlLanguageConfidence: Double
    ) {
        self.isKnownSystemWord = isKnownSystemWord
        self.isCloseTypoInLanguage = isCloseTypoInLanguage
        self.mlLanguageConfidence = mlLanguageConfidence
    }
}

/// Protocol abstracting macOS system dictionaries and Apple `NaturalLanguage` ML models
/// so unit tests stay deterministic while the live app uses full on-device Apple intelligence.
public protocol LinguisticOracle: Sendable {
    /// Evaluates `word` in `language`, optionally using `recentContext` (previous 1–2 words)
    /// for neural language identification, and optionally checks whether `word` is a close typo
    /// (used for the current active layout to prevent false alarms on 1-letter English/Russian typos).
    func assess(
        word: String,
        language: SupportedLanguage,
        recentContext: [String],
        checkTypoShield: Bool
    ) -> OracleAssessment

    /// Pre-warms XPC spellcheckers and neural embeddings off the critical typing path.
    func warmUp()
}

/// No-op oracle used when Apple AI / system dictionaries are disabled or in pure n-gram tests.
public struct NullLinguisticOracle: LinguisticOracle {
    public init() {}

    public func assess(
        word: String,
        language: SupportedLanguage,
        recentContext: [String],
        checkTypoShield: Bool
    ) -> OracleAssessment {
        .empty
    }

    public func warmUp() {}
}

/// On-device Apple intelligence oracle combining:
/// 1. `NSSpellChecker.shared` (~100,000+ inflected words for EN, RU, HE) + LRU cache
/// 2. `NLEmbedding.wordEmbedding` (instant in-process neural vocabulary lookup)
/// 3. `NLLanguageRecognizer` (Apple on-device neural language identifier with sliding context)
/// 4. Distance-1 Typo Shield (`NSSpellChecker.guesses` + Levenshtein <= 1)
public final class AppleLinguisticOracle: LinguisticOracle, @unchecked Sendable {
    public static let shared = AppleLinguisticOracle()

    private struct CacheKey: Hashable {
        let word: String
        let language: SupportedLanguage
    }

    private let lock = NSLock()
    private var spellCache: [CacheKey: Bool] = [:]
    private var typoCache: [CacheKey: Bool] = [:]
    private var availableSpellLanguages: Set<String> = []
    private var embeddings: [SupportedLanguage: NLEmbedding] = [:]
    private var recognizer: NLLanguageRecognizer?
    private var isWarmedUp = false
    private let maxCacheEntries = 4096

    public init() {}

    public func warmUp() {
        lock.lock()
        if isWarmedUp {
            lock.unlock()
            return
        }
        isWarmedUp = true
        lock.unlock()

        // Load on-device neural word embeddings (instant in-process lookup where available).
        var loadedEmbeddings: [SupportedLanguage: NLEmbedding] = [:]
        for lang in SupportedLanguage.allCases {
            if let emb = NLEmbedding.wordEmbedding(for: Self.nlLanguage(for: lang)) {
                loadedEmbeddings[lang] = emb
            }
        }

        let nlRecognizer = NLLanguageRecognizer()
        nlRecognizer.languageConstraints = SupportedLanguage.allCases.map(Self.nlLanguage(for:))

        // Warm up AppleSpell XPC service for installed languages on a background check.
        let spellChecker = NSSpellChecker.shared
        let available = Set(spellChecker.availableLanguages)

        for (langCode, sample) in [("en", "hello"), ("ru", "привет"), ("he", "תודה"), ("uk", "привіт")] where available.contains(langCode) {
            _ = spellChecker.checkSpelling(
                of: sample,
                startingAt: 0,
                language: langCode,
                wrap: false,
                inSpellDocumentWithTag: 0,
                wordCount: nil
            )
        }

        lock.lock()
        self.embeddings = loadedEmbeddings
        self.recognizer = nlRecognizer
        self.availableSpellLanguages = available
        lock.unlock()
    }

    public func assess(
        word: String,
        language: SupportedLanguage,
        recentContext: [String],
        checkTypoShield: Bool
    ) -> OracleAssessment {
        let lower = word.lowercased()
        guard lower.count >= 2 else { return .empty }

        // Ensure initialized lazily if warmUp wasn't awaited yet.
        ensureInitialized()

        let knownWord = isKnownSystemWord(lower, language: language)
        let closeTypo: Bool
        if checkTypoShield && !knownWord && lower.count >= 3 && lower.count <= 18 {
            closeTypo = isCloseTypo(lower, language: language)
        } else {
            closeTypo = false
        }

        let mlConfidence = computeMLConfidence(
            word: lower,
            language: language,
            recentContext: recentContext
        )

        return OracleAssessment(
            isKnownSystemWord: knownWord,
            isCloseTypoInLanguage: closeTypo,
            mlLanguageConfidence: mlConfidence
        )
    }

    // MARK: - Internal Lookups

    private func ensureInitialized() {
        lock.lock()
        let needsInit = !isWarmedUp
        lock.unlock()
        if needsInit {
            warmUp()
        }
    }

    private func isKnownSystemWord(_ lower: String, language: SupportedLanguage) -> Bool {
        // 1. Fast O(1) check against in-process Apple neural word embedding (~0.01ms).
        lock.lock()
        let embedding = embeddings[language]
        let cached = spellCache[CacheKey(word: lower, language: language)]
        let available = availableSpellLanguages
        lock.unlock()

        if let embedding, embedding.contains(lower) {
            return true
        }
        if let cached {
            return cached
        }

        // 2. Full macOS system dictionary via NSSpellChecker (~0.2-0.5ms, then cached).
        let langCode = language.tisLanguageCode
        guard available.contains(langCode) else {
            return false
        }

        let range = NSSpellChecker.shared.checkSpelling(
            of: lower,
            startingAt: 0,
            language: langCode,
            wrap: false,
            inSpellDocumentWithTag: 0,
            wordCount: nil
        )
        var isValid = (range.location == NSNotFound)

        // Guard against macOS Hebrew spellchecker edge case where non-final forms at word end
        // or pure gibberish can occasionally pass unflagged.
        if isValid && language == .hebrew {
            if let last = lower.last, Self.hebrewNonFinalForms.contains(last) {
                isValid = false
            }
        }

        lock.lock()
        if spellCache.count >= maxCacheEntries {
            spellCache.removeAll(keepingCapacity: true)
        }
        spellCache[CacheKey(word: lower, language: language)] = isValid
        lock.unlock()

        return isValid
    }

    private func isCloseTypo(_ lower: String, language: SupportedLanguage) -> Bool {
        let key = CacheKey(word: lower, language: language)

        lock.lock()
        if let cached = typoCache[key] {
            lock.unlock()
            return cached
        }
        let available = availableSpellLanguages
        lock.unlock()

        let langCode = language.tisLanguageCode
        guard available.contains(langCode) else {
            return false
        }

        let nsRange = NSRange(location: 0, length: lower.utf16.count)
        let guesses = NSSpellChecker.shared.guesses(
            forWordRange: nsRange,
            in: lower,
            language: langCode,
            inSpellDocumentWithTag: 0
        ) ?? []

        // A word is protected by the Typo Shield only if macOS suggests a real correction within
        // Damerau-Levenshtein distance 1 (single transposition, insertion, deletion, or substitution)
        // — e.g., "teh" -> "the", "helo" -> "hello", "recieve" -> "receive", "привте" -> "привет".
        let hasDistanceOneGuess = guesses.prefix(4).contains { guess in
            let normalizedGuess = guess.lowercased()
            guard !normalizedGuess.contains(" "), normalizedGuess != lower else { return false }
            return Self.damerauLevenshteinDistance(lower, normalizedGuess) <= 1
        }

        lock.lock()
        if typoCache.count >= maxCacheEntries {
            typoCache.removeAll(keepingCapacity: true)
        }
        typoCache[key] = hasDistanceOneGuess
        lock.unlock()

        return hasDistanceOneGuess
    }

    private func computeMLConfidence(
        word: String,
        language: SupportedLanguage,
        recentContext: [String]
    ) -> Double {
        // Only run NLLanguageRecognizer on words of length >= 4 or with sliding context,
        // where Apple's neural model has strong discriminative signal.
        guard word.count >= 4 || !recentContext.isEmpty else { return 0.0 }

        let phrase = recentContext.isEmpty ? word : (recentContext.suffix(2).joined(separator: " ") + " " + word)
        let targetNL = Self.nlLanguage(for: language)

        lock.lock()
        defer { lock.unlock() }
        guard let recognizer else { return 0.0 }

        recognizer.reset()
        recognizer.processString(phrase)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 8)

        let targetProb = hypotheses[targetNL] ?? 0.0
        var total = 0.0
        for lang in SupportedLanguage.allCases {
            total += hypotheses[Self.nlLanguage(for: lang)] ?? 0.0
        }

        guard total > 0.05 else { return 0.0 }
        return targetProb / total
    }

    private static func nlLanguage(for language: SupportedLanguage) -> NLLanguage {
        switch language {
        case .english: return .english
        case .russian: return .russian
        case .hebrew: return .hebrew
        case .ukrainian: return .ukrainian
        case .arabic: return .arabic
        case .german: return .german
        case .french: return .french
        case .spanish: return .spanish
        case .polish: return .polish
        }
    }

    private static let hebrewNonFinalForms: Set<Character> = ["כ", "מ", "נ", "פ", "צ"]

    /// Optimal string alignment / Damerau-Levenshtein distance (treats adjacent transpositions
    /// like `teh` <-> `the` and `recieve` <-> `receive` as distance 1).
    public static func damerauLevenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        let m = a.count
        let n = b.count
        if m == 0 { return n }
        if n == 0 { return m }
        if abs(m - n) > 2 { return abs(m - n) }

        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in 0...m { dp[i][0] = i }
        for j in 0...n { dp[0][j] = j }

        for i in 1...m {
            for j in 1...n {
                let cost = (a[i - 1] == b[j - 1]) ? 0 : 1
                var best = min(
                    dp[i - 1][j] + 1,       // deletion
                    dp[i][j - 1] + 1,       // insertion
                    dp[i - 1][j - 1] + cost // substitution
                )
                if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] {
                    best = min(best, dp[i - 2][j - 2] + 1) // transposition
                }
                dp[i][j] = best
            }
        }
        return dp[m][n]
    }
}
