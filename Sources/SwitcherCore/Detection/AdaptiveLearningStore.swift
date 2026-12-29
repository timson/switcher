import Foundation

/// Tracks a lightweight sliding window of recent committed words within the active text field
/// to provide contextual language momentum and cross-word confirmation.
/// Cleared immediately on mouse click, navigation, app switch, pause, or secure input.
public struct TypingContextTracker: Sendable {
    public struct ContextItem: Equatable, Sendable {
        public let text: String
        public let entries: [KeystrokeEntry]
        public let language: SupportedLanguage
        public let wasValidInLanguage: Bool
        public let trailingBoundaryReason: WordBoundaryReason?

        public init(
            text: String,
            entries: [KeystrokeEntry],
            language: SupportedLanguage,
            wasValidInLanguage: Bool,
            trailingBoundaryReason: WordBoundaryReason? = nil
        ) {
            self.text = text
            self.entries = entries
            self.language = language
            self.wasValidInLanguage = wasValidInLanguage
            self.trailingBoundaryReason = trailingBoundaryReason
        }
    }

    public private(set) var items: [ContextItem] = []
    public let maxItems: Int

    public init(maxItems: Int = 4) {
        self.maxItems = max(1, maxItems)
    }

    public mutating func record(
        text: String,
        entries: [KeystrokeEntry],
        language: SupportedLanguage,
        wasValidInLanguage: Bool,
        trailingBoundaryReason: WordBoundaryReason? = nil
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items.append(ContextItem(
            text: trimmed,
            entries: entries,
            language: language,
            wasValidInLanguage: wasValidInLanguage,
            trailingBoundaryReason: trailingBoundaryReason
        ))
        if items.count > maxItems {
            items.removeFirst(items.count - maxItems)
        }
    }

    public mutating func clear() {
        items.removeAll(keepingCapacity: true)
    }

    /// Number of immediately preceding consecutive valid words typed in `language`.
    /// Used to create gentle same-language inertia against mid-sentence false alarms.
    public func consecutiveValidStreak(in language: SupportedLanguage) -> Int {
        var streak = 0
        for item in items.reversed() {
            if item.language == language && item.wasValidInLanguage {
                streak += 1
            } else {
                break
            }
        }
        return streak
    }

    /// Recent valid words in `language` (up to 2) for Apple `NLLanguageRecognizer` contextual scoring.
    public func recentWords(for language: SupportedLanguage) -> [String] {
        items.suffix(2)
            .filter { $0.language == language && $0.wasValidInLanguage }
            .map(\.text)
    }

    /// If the immediately preceding word was an ambiguous/unrecognized token (e.g., a short 2-letter
    /// mistyped Russian/Hebrew word like `jy` -> `он` or `kt` -> `לא`), returns its entries so the
    /// detector can check whether the previous word ALSO makes sense in a competing target language.
    public var previousAmbiguousEntries: [KeystrokeEntry]? {
        guard let last = items.last, !last.wasValidInLanguage else {
            return nil
        }
        return last.entries
    }

    /// Returns the immediately preceding short (1–2 keystroke) unrecognized word separated by Space
    /// so retroactive auto-correction can heal two-word mistypes atomically (e.g., `yt hf,jnftn` -> `не работает`,
    /// `d rjycjkb` -> `в консоли`).
    public var previousShortHealCandidate: ContextItem? {
        guard let last = items.last,
              !last.wasValidInLanguage,
              last.trailingBoundaryReason == .space,
              last.entries.count >= 1 && last.entries.count <= 2 else {
            return nil
        }
        return last
    }
}

/// Immutable, `Sendable` hot-path snapshot of learned self-adaptation patterns used by `LanguageDetector`
/// (< 10 µs per evaluation, 100% offline).
public struct AdaptivePatternSnapshot: Equatable, Sendable {
    public static let empty = AdaptivePatternSnapshot()

    public let ignoredWords: Set<String>
    public let learnedProtectedSuffixes: Set<String>
    public let learnedProtectedPrefixes: Set<String>
    public let trigramWeights: [String: [SupportedLanguage: Double]]
    public let extraConfidenceMargin: Double

    public init(
        ignoredWords: Set<String> = [],
        learnedProtectedSuffixes: Set<String> = [],
        learnedProtectedPrefixes: Set<String> = [],
        trigramWeights: [String: [SupportedLanguage: Double]] = [:],
        extraConfidenceMargin: Double = 0.0
    ) {
        self.ignoredWords = ignoredWords
        self.learnedProtectedSuffixes = learnedProtectedSuffixes
        self.learnedProtectedPrefixes = learnedProtectedPrefixes
        self.trigramWeights = trigramWeights
        self.extraConfidenceMargin = extraConfidenceMargin
    }

    /// Fast (< 10 µs) protection check against ignored exact words, normalized punctuation stems,
    /// morphological/identifier derivatives (`<word>'s`, `<word>-*`, `<word>_*`, `<word><digits>`),
    /// learned domain/extension suffixes (`.ext`), and learned identifier prefixes (`prefix*`).
    public func isProtectedToken(_ rawLowerWord: String) -> Bool {
        let raw = rawLowerWord.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return false }

        if ignoredWords.contains(raw) {
            return true
        }

        let stem = AdaptiveLearningStore.normalizeStem(raw)
        if !stem.isEmpty && ignoredWords.contains(stem) {
            return true
        }

        // Derivatives of ignored words: `<ignored>'s`, `<ignored>-*`, `<ignored>_*`, `<ignored><digits>`.
        if !ignoredWords.isEmpty && !stem.isEmpty {
            if stem.hasSuffix("'s") {
                let base = String(stem.dropLast(2))
                if base.count >= 2 && ignoredWords.contains(base) {
                    return true
                }
            }
            if let dashIdx = stem.firstIndex(of: "-"), dashIdx > stem.startIndex {
                let base = String(stem[..<dashIdx])
                if base.count >= 4 && ignoredWords.contains(base) {
                    return true
                }
            }
            if let underIdx = stem.firstIndex(of: "_"), underIdx > stem.startIndex {
                let base = String(stem[..<underIdx])
                if base.count >= 4 && ignoredWords.contains(base) {
                    return true
                }
            }
            if let lastScalar = stem.unicodeScalars.last, lastScalar.value >= 0x30 && lastScalar.value <= 0x39 {
                var endIdx = stem.endIndex
                while endIdx > stem.startIndex {
                    let prevIdx = stem.index(before: endIdx)
                    let ch = stem[prevIdx]
                    if ch.isASCII && ch.isNumber {
                        endIdx = prevIdx
                    } else {
                        break
                    }
                }
                if endIdx < stem.endIndex {
                    let base = String(stem[..<endIdx])
                    if base.count >= 4 && ignoredWords.contains(base) {
                        return true
                    }
                }
            }
        }

        // Learned domain / extension suffix match (e.g., `db.mycorp` when `mycorp` is learned).
        if !learnedProtectedSuffixes.isEmpty {
            if let dotIdx = stem.lastIndex(of: "."), dotIdx > stem.startIndex {
                let ext = String(stem[stem.index(after: dotIdx)...])
                if !ext.isEmpty && learnedProtectedSuffixes.contains(ext) {
                    return true
                }
            } else if raw.hasPrefix(".") {
                let ext = String(raw.dropFirst())
                if !ext.isEmpty && learnedProtectedSuffixes.contains(ext) {
                    return true
                }
            }
        }

        // Learned identifier prefix match (e.g., `drenera2` / `drenerax` when `drenera` is learned).
        if !learnedProtectedPrefixes.isEmpty && !stem.isEmpty {
            for prefix in learnedProtectedPrefixes {
                if stem.count >= prefix.count && stem.count <= prefix.count + 5 && stem.hasPrefix(prefix) {
                    return true
                }
            }
        }

        return false
    }

    /// Averages learned character trigram log-odds weights for `"^" + cleanedLowerWord + "$"` in `language`,
    /// clamped to `[-0.50, +0.50]`.
    public func trigramScoreAdjustment(for cleanedLowerWord: String, language: SupportedLanguage) -> Double {
        guard !trigramWeights.isEmpty, !cleanedLowerWord.isEmpty else { return 0.0 }
        let trigrams = AdaptiveLearningStore.extractTrigrams(from: "^" + cleanedLowerWord + "$")
        guard !trigrams.isEmpty else { return 0.0 }

        var sum = 0.0
        for tri in trigrams {
            if let langWeight = trigramWeights[tri]?[language] {
                sum += langWeight
            }
        }
        guard sum != 0.0 else { return 0.0 }
        let average = sum / Double(trigrams.count)
        return min(0.50, max(-0.50, average))
    }
}

/// Locally persisted self-learning false-positive reduction engine (100% offline):
/// - Edge-punctuation stem normalization (`"tim,"` -> `"tim"`)
/// - Undo once -> session ignore; undo twice (or explicit "Never switch") -> permanent never-switch word
/// - Learned protected domain/extension suffixes (`*.lan`, `*.mycorp`) after 2+ distinct stems undone
/// - Learned protected identifier prefixes (`drenera*`) after 2+ distinct undone stems share a 4+ letter prefix
/// - Online character trigram log-odds adaptation from undos and manual conversions
/// - Per-app dynamic confidence margin bonus (+0.18 on undo, decaying -0.03 on clean auto-switches)
/// - Manual Convert (`⌘⇧Z`) twice on the same mistyped token -> learned forced-switch preference
@MainActor
public final class AdaptiveLearningStore: ObservableObject {
    private enum Keys {
        static let permanentIgnoredWords = "switcher.adaptive.permanentIgnoredWords"
        static let undoCounts = "switcher.adaptive.undoCounts"
        static let learnedSwitchRules = "switcher.adaptive.learnedSwitchRules"
        static let manualConvertCounts = "switcher.adaptive.manualConvertCounts"
        static let learnedProtectedSuffixes = "switcher.adaptive.learnedProtectedSuffixes"
        static let suffixObservedStems = "switcher.adaptive.suffixObservedStems"
        static let learnedProtectedPrefixes = "switcher.adaptive.learnedProtectedPrefixes"
        static let recentUndoneStems = "switcher.adaptive.recentUndoneStems"
        static let trigramWeights = "switcher.adaptive.trigramWeights"
        static let perAppMarginBonus = "switcher.adaptive.perAppMarginBonus"
    }

    private nonisolated static let edgePunctuationChars: Set<Character> = [
        ".", ",", ";", ":", "!", "?", "\"", "'", "(", ")", "[", "]", "«", "»"
    ]
    private static let maxTrigramEntries = 1_500
    private static let maxRecentUndoneStems = 500

    /// Words ignored only for the current app session.
    @Published public private(set) var sessionIgnoredWords: Set<String> = []

    /// Words permanently whitelisted (never auto-switched), persisted across launches.
    @Published public private(set) var permanentIgnoredWords: Set<String>

    /// Learned forced auto-switch mappings: lowercased raw typed token -> target language.
    @Published public private(set) var learnedSwitchRules: [String: SupportedLanguage]

    /// Learned protected domain / file-extension suffixes (e.g., `"lan"`, `"mycorp"`).
    @Published public private(set) var learnedProtectedSuffixes: Set<String>

    /// Learned protected identifier prefixes of length 4–12 (e.g., `"drenera"`).
    @Published public private(set) var learnedProtectedPrefixes: Set<String>

    /// Per-application dynamic extra confidence margin raised by false-positive undos and decayed on clean switches.
    @Published public private(set) var perAppMarginBonus: [String: Double]

    private var undoCounts: [String: Int]
    private var manualConvertCounts: [String: Int]
    private var suffixObservedStems: [String: Set<String>]
    private var recentUndoneStems: Set<String>
    // Keep the detector's native representation. Snapshots share this storage until the next edit.
    private var trigramWeights: [String: [SupportedLanguage: Double]] {
        didSet { trigramWeightsChanged = true }
    }
    private var trigramWeightsChanged = false
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedPermanent = defaults.stringArray(forKey: Keys.permanentIgnoredWords) ?? []
        self.permanentIgnoredWords = Set(storedPermanent.map { $0.lowercased() })

        self.undoCounts = (defaults.dictionary(forKey: Keys.undoCounts) as? [String: Int]) ?? [:]
        self.manualConvertCounts = (defaults.dictionary(forKey: Keys.manualConvertCounts) as? [String: Int]) ?? [:]

        let rawRules = (defaults.dictionary(forKey: Keys.learnedSwitchRules) as? [String: String]) ?? [:]
        var decodedRules: [String: SupportedLanguage] = [:]
        for (token, langRaw) in rawRules {
            if let lang = SupportedLanguage(rawValue: langRaw) {
                decodedRules[token.lowercased()] = lang
            }
        }
        self.learnedSwitchRules = decodedRules

        let storedSuffixes = defaults.stringArray(forKey: Keys.learnedProtectedSuffixes) ?? []
        self.learnedProtectedSuffixes = Set(storedSuffixes.map { $0.lowercased() }.filter { !$0.isEmpty })

        let rawSuffixStems = (defaults.dictionary(forKey: Keys.suffixObservedStems) as? [String: [String]]) ?? [:]
        var decodedSuffixStems: [String: Set<String>] = [:]
        for (ext, stems) in rawSuffixStems {
            decodedSuffixStems[ext.lowercased()] = Set(stems.map { $0.lowercased() })
        }
        self.suffixObservedStems = decodedSuffixStems

        let storedPrefixes = defaults.stringArray(forKey: Keys.learnedProtectedPrefixes) ?? []
        self.learnedProtectedPrefixes = Set(storedPrefixes.map { $0.lowercased() }.filter { !$0.isEmpty })

        let storedRecentStems = defaults.stringArray(forKey: Keys.recentUndoneStems) ?? []
        self.recentUndoneStems = Set(storedRecentStems.map { $0.lowercased() }.filter { !$0.isEmpty })

        var decodedTrigrams: [String: [SupportedLanguage: Double]] = [:]
        if let rawTrigrams = defaults.dictionary(forKey: Keys.trigramWeights) as? [String: [String: Any]] {
            for (tri, langMap) in rawTrigrams {
                var inner: [SupportedLanguage: Double] = [:]
                for (langRaw, val) in langMap {
                    guard let language = SupportedLanguage(rawValue: langRaw),
                          let weight = (val as? NSNumber)?.doubleValue,
                          abs(weight) > 0.0001 else { continue }
                    inner[language] = weight
                }
                if !inner.isEmpty {
                    decodedTrigrams[tri] = inner
                }
            }
        }
        self.trigramWeights = decodedTrigrams

        var decodedAppMargins: [String: Double] = [:]
        if let rawMargins = defaults.dictionary(forKey: Keys.perAppMarginBonus) {
            for (bundleID, val) in rawMargins {
                if let d = val as? Double, d > 0.001 {
                    decodedAppMargins[bundleID] = min(0.75, d)
                } else if let n = val as? NSNumber, n.doubleValue > 0.001 {
                    decodedAppMargins[bundleID] = min(0.75, n.doubleValue)
                }
            }
        }
        self.perAppMarginBonus = decodedAppMargins
    }

    /// Normalizes a token by trimming whitespace, lowercasing, and stripping leading/trailing
    /// sentence punctuation while preserving internal characters (e.g., `nas.lan`, `my-app`, `tim's`).
    public nonisolated static func normalizeStem(_ word: String) -> String {
        let lower = word.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return "" }
        var chars = Array(lower)
        while let first = chars.first, edgePunctuationChars.contains(first) {
            chars.removeFirst()
        }
        while let last = chars.last, edgePunctuationChars.contains(last) {
            chars.removeLast()
        }
        return String(chars)
    }

    /// Extracts overlapping character trigrams from `paddedWord` (e.g., `"^tim$"` -> `["^ti", "tim", "im$"]`).
    public nonisolated static func extractTrigrams(from paddedWord: String) -> [String] {
        let chars = Array(paddedWord)
        guard chars.count >= 3 else { return [] }
        var result: [String] = []
        result.reserveCapacity(chars.count - 2)
        for i in 0..<(chars.count - 2) {
            result.append(String([chars[i], chars[i + 1], chars[i + 2]]))
        }
        return result
    }

    /// Union of session-ignored and permanently learned never-switch words.
    public var allIgnoredWords: Set<String> {
        sessionIgnoredWords.union(permanentIgnoredWords)
    }

    /// Builds a lightweight `Sendable` snapshot of all learned patterns for `LanguageDetector`.
    public func patternSnapshot(forBundleID bundleID: String? = nil) -> AdaptivePatternSnapshot {
        let extraMargin = bundleID.flatMap { perAppMarginBonus[$0] } ?? 0.0
        return AdaptivePatternSnapshot(
            ignoredWords: allIgnoredWords,
            learnedProtectedSuffixes: learnedProtectedSuffixes,
            learnedProtectedPrefixes: learnedProtectedPrefixes,
            trigramWeights: trigramWeights,
            extraConfidenceMargin: extraMargin
        )
    }

    /// Records that the user undid (or fought back against) an auto-switch for `word`.
    /// First undo ignores for the session (both raw token & normalized stem); second undo permanently learns it.
    /// Also generalizes suffixes (`.ext`), identifier prefixes (`prefix*`), character trigram weights,
    /// and per-app confidence margins.
    @discardableResult
    public func recordUndo(
        for word: String,
        originalLanguage: SupportedLanguage? = nil,
        falseTargetLanguage: SupportedLanguage? = nil,
        falseProjectedWord: String? = nil,
        appBundleID: String? = nil
    ) -> Bool {
        let normalized = normalize(word)
        let stem = Self.normalizeStem(word)
        let hasWord = !normalized.isEmpty
        let hasApp = appBundleID.map { !$0.isEmpty } ?? false
        guard hasWord || hasApp else { return false }

        var promotedToPermanent = false

        if hasWord {
            sessionIgnoredWords.insert(normalized)
            learnedSwitchRules.removeValue(forKey: normalized)

            if !stem.isEmpty {
                sessionIgnoredWords.insert(stem)
                learnedSwitchRules.removeValue(forKey: stem)
            }

            let countKey = stem.isEmpty ? normalized : stem
            let nextCount = (undoCounts[countKey] ?? 0) + 1
            undoCounts[countKey] = nextCount

            if nextCount >= 2 {
                permanentIgnoredWords.insert(countKey)
                if normalized != countKey {
                    permanentIgnoredWords.insert(normalized)
                }
                promotedToPermanent = true
            }

            // Generalization 1: Protected domain / extension suffixes (`stem.ext`).
            if !stem.isEmpty && !stem.contains(" "),
               let dotIdx = stem.lastIndex(of: "."),
               dotIdx > stem.startIndex {
                let hostPart = String(stem[..<dotIdx])
                let extPart = String(stem[stem.index(after: dotIdx)...])
                if hostPart.count >= 1,
                   extPart.count >= 2 && extPart.count <= 12,
                   extPart.allSatisfy(\.isLetter) {
                    var observed = suffixObservedStems[extPart] ?? []
                    observed.insert(hostPart)
                    suffixObservedStems[extPart] = observed
                    if observed.count >= 2 {
                        learnedProtectedSuffixes.insert(extPart)
                    }
                }
            }

            // Generalization 2: Protected identifier prefixes (2+ distinct undone stems sharing >= 4 leading letters).
            if !stem.isEmpty && !stem.contains(" ") && !stem.contains(".")
                && stem.count >= 4
                && (stem.first?.isLetter == true)
                && stem.allSatisfy({ $0.isLetter || $0.isNumber }) {
                for existing in recentUndoneStems where existing != stem {
                    let shared = Self.commonLeadingLetterPrefix(stem, existing, maxLength: 12)
                    if shared.count >= 4 {
                        learnedProtectedPrefixes.insert(shared)
                    }
                }
                recentUndoneStems.insert(stem)
                if recentUndoneStems.count > Self.maxRecentUndoneStems {
                    if let victim = recentUndoneStems.first(where: { $0 != stem }) {
                        recentUndoneStems.remove(victim)
                    }
                }
            }

            // Generalization 3: Online character trigram log-odds adaptation.
            if !stem.contains(" ") {
                if let origLang = originalLanguage, stem.filter(\.isLetter).count >= 3 {
                    for tri in Self.extractTrigrams(from: "^" + stem + "$") {
                        adjustTrigramWeight(tri, language: origLang, delta: 0.14)
                    }
                }
                if let falseLang = falseTargetLanguage, let falseWord = falseProjectedWord {
                    let falseStem = Self.normalizeStem(falseWord)
                    if !falseStem.contains(" ") && falseStem.filter(\.isLetter).count >= 3 {
                        for tri in Self.extractTrigrams(from: "^" + falseStem + "$") {
                            adjustTrigramWeight(tri, language: falseLang, delta: -0.10)
                        }
                    }
                }
            }
        }

        // Generalization 4: Per-app dynamic confidence margin bonus.
        if let appBundleID, !appBundleID.isEmpty {
            let current = perAppMarginBonus[appBundleID] ?? 0.0
            perAppMarginBonus[appBundleID] = min(0.75, current + 0.18)
        }

        persist()
        return promotedToPermanent
    }

    /// Gently decays an app's extra confidence margin after a clean (non-undone) auto-switch.
    public func recordCleanAutoSwitch(in appBundleID: String?) {
        guard let appBundleID, !appBundleID.isEmpty,
              let current = perAppMarginBonus[appBundleID],
              current > 0.0 else {
            return
        }
        let next = current - 0.03
        if next <= 0.001 {
            perAppMarginBonus.removeValue(forKey: appBundleID)
        } else {
            perAppMarginBonus[appBundleID] = next
        }
        persist()
    }

    /// Resets the dynamic extra confidence margin for `appBundleID`.
    public func resetPerAppMargin(for appBundleID: String) {
        if perAppMarginBonus.removeValue(forKey: appBundleID) != nil {
            persist()
        }
    }

    /// Explicitly adds a custom word (or `*.ext` / `.ext` suffix pattern) to the permanent never-switch whitelist.
    public func addPermanentIgnoredWord(_ word: String) {
        let normalized = normalize(word)
        guard !normalized.isEmpty else { return }

        // Support direct `*.lan` or `.lan` suffix registration.
        if normalized.hasPrefix("*.") || normalized.hasPrefix(".") {
            let rawExt = normalized.hasPrefix("*.")
                ? String(normalized.dropFirst(2))
                : String(normalized.dropFirst(1))
            if rawExt.count >= 2 && rawExt.count <= 12 && rawExt.allSatisfy({ $0.isASCII && $0.isLetter }) {
                addLearnedProtectedSuffix(rawExt)
                return
            }
        }

        let stem = Self.normalizeStem(normalized)
        if !stem.isEmpty {
            permanentIgnoredWords.insert(stem)
            learnedSwitchRules.removeValue(forKey: stem)
        }
        if normalized != stem {
            permanentIgnoredWords.insert(normalized)
            learnedSwitchRules.removeValue(forKey: normalized)
        }
        persist()
    }

    /// Removes a word from the permanent never-switch whitelist.
    public func removePermanentIgnoredWord(_ word: String) {
        let normalized = normalize(word)
        let stem = Self.normalizeStem(normalized)
        permanentIgnoredWords.remove(normalized)
        sessionIgnoredWords.remove(normalized)
        undoCounts.removeValue(forKey: normalized)
        if !stem.isEmpty {
            permanentIgnoredWords.remove(stem)
            sessionIgnoredWords.remove(stem)
            undoCounts.removeValue(forKey: stem)
        }
        persist()
    }

    /// Registers a domain/extension suffix (e.g., `"lan"` or `"*.lan"`) as protected from auto-switching.
    public func addLearnedProtectedSuffix(_ suffix: String) {
        var cleaned = normalize(suffix)
        if cleaned.hasPrefix("*.") {
            cleaned = String(cleaned.dropFirst(2))
        } else if cleaned.hasPrefix(".") {
            cleaned = String(cleaned.dropFirst(1))
        }
        guard cleaned.count >= 2 && cleaned.count <= 12 && cleaned.allSatisfy(\.isLetter) else { return }
        learnedProtectedSuffixes.insert(cleaned)
        persist()
    }

    /// Removes a learned protected domain/extension suffix.
    public func removeLearnedProtectedSuffix(_ suffix: String) {
        var cleaned = normalize(suffix)
        if cleaned.hasPrefix("*.") {
            cleaned = String(cleaned.dropFirst(2))
        } else if cleaned.hasPrefix(".") {
            cleaned = String(cleaned.dropFirst(1))
        }
        learnedProtectedSuffixes.remove(cleaned)
        suffixObservedStems.removeValue(forKey: cleaned)
        persist()
    }

    /// Removes a learned protected identifier prefix.
    public func removeLearnedProtectedPrefix(_ prefix: String) {
        var cleaned = normalize(prefix)
        if cleaned.hasSuffix("*") {
            cleaned = String(cleaned.dropLast())
        }
        learnedProtectedPrefixes.remove(cleaned)
        persist()
    }

    /// Records a manual conversion (`⌘⇧Z`) from `originalWord` to `targetLanguage`.
    /// Converting the same mistyped token twice teaches Switcher to auto-convert it automatically.
    @discardableResult
    public func recordManualConversion(
        from originalWord: String,
        to targetLanguage: SupportedLanguage,
        convertedWord: String? = nil
    ) -> Bool {
        let normalized = normalize(originalWord)
        guard normalized.count >= 2 else { return false }

        let key = "\(normalized)::\(targetLanguage.rawValue)"
        let nextCount = (manualConvertCounts[key] ?? 0) + 1
        manualConvertCounts[key] = nextCount

        var learned = false
        if nextCount >= 2 {
            permanentIgnoredWords.remove(normalized)
            sessionIgnoredWords.remove(normalized)
            learnedSwitchRules[normalized] = targetLanguage
            learned = true
        }

        if let conv = convertedWord {
            let convStem = Self.normalizeStem(conv)
            if !convStem.contains(" ") && convStem.filter(\.isLetter).count >= 3 {
                for tri in Self.extractTrigrams(from: "^" + convStem + "$") {
                    adjustTrigramWeight(tri, language: targetLanguage, delta: 0.12)
                }
            }
        }

        persist()
        return learned
    }

    public func removeLearnedSwitchRule(for word: String) {
        let normalized = normalize(word)
        learnedSwitchRules.removeValue(forKey: normalized)
        persist()
    }

    /// Registers an "Always Convert" rule from a user-entered **target** word (e.g., `"деплой"` -> `.russian`),
    /// automatically deriving its mistyped key-sequence forms on every other layout via `mapper.convertText`.
    /// Returns the number of mistyped trigger tokens added.
    @discardableResult
    public func addAlwaysConvertTargetWord(
        _ targetWord: String,
        targetLanguage: SupportedLanguage,
        sourceLanguages: [SupportedLanguage],
        mapper: KeycodeLayoutMapper
    ) -> Int {
        let cleaned = normalize(targetWord)
        guard cleaned.count >= 2 else { return 0 }

        var added = 0
        for sourceLang in sourceLanguages where sourceLang != targetLanguage {
            let mistyped = normalize(mapper.convertText(cleaned, from: targetLanguage, to: sourceLang))
            guard mistyped.count >= 2, mistyped != cleaned else { continue }
            permanentIgnoredWords.remove(mistyped)
            sessionIgnoredWords.remove(mistyped)
            learnedSwitchRules[mistyped] = targetLanguage
            added += 1
        }
        if added > 0 {
            persist()
        }
        return added
    }

    public func clearSessionIgnoredWords() {
        sessionIgnoredWords.removeAll()
    }

    public func clearAllLearnedData() {
        sessionIgnoredWords.removeAll()
        permanentIgnoredWords.removeAll()
        learnedSwitchRules.removeAll()
        learnedProtectedSuffixes.removeAll()
        learnedProtectedPrefixes.removeAll()
        perAppMarginBonus.removeAll()
        undoCounts.removeAll()
        manualConvertCounts.removeAll()
        suffixObservedStems.removeAll()
        recentUndoneStems.removeAll()
        trigramWeights.removeAll()
        persist()
    }

    /// Replaces persisted learned data (used when importing from `~/.config/switcher/config.json`).
    public func replaceAllLearnedData(
        permanentIgnoredWords: Set<String>,
        learnedSwitchRules: [String: SupportedLanguage],
        learnedProtectedSuffixes: Set<String> = [],
        learnedProtectedPrefixes: Set<String> = []
    ) {
        self.permanentIgnoredWords = Set(permanentIgnoredWords.map { normalize($0) }.filter { !$0.isEmpty })
        var cleanedRules: [String: SupportedLanguage] = [:]
        for (k, v) in learnedSwitchRules {
            let norm = normalize(k)
            if !norm.isEmpty {
                cleanedRules[norm] = v
            }
        }
        self.learnedSwitchRules = cleanedRules
        self.learnedProtectedSuffixes = Set(
            learnedProtectedSuffixes
                .map { normalize($0) }
                .filter { $0.count >= 2 && $0.count <= 12 && $0.allSatisfy(\.isLetter) }
        )
        self.learnedProtectedPrefixes = Set(
            learnedProtectedPrefixes
                .map { normalize($0) }
                .filter { $0.count >= 4 && $0.count <= 12 && $0.allSatisfy(\.isLetter) }
        )
        persist()
    }

    private func adjustTrigramWeight(_ trigram: String, language: SupportedLanguage, delta: Double) {
        var langMap = trigramWeights[trigram] ?? [:]
        let updated = min(0.80, max(-0.80, (langMap[language] ?? 0.0) + delta))
        langMap[language] = abs(updated) > 0.0001 ? updated : nil
        trigramWeights[trigram] = langMap.isEmpty ? nil : langMap

        if trigramWeights.count > Self.maxTrigramEntries {
            pruneTrigramWeights()
        }
    }

    private func pruneTrigramWeights() {
        let excess = trigramWeights.count - Self.maxTrigramEntries
        guard excess > 0 else { return }
        let sortedByWeakest = trigramWeights
            .map { (key: $0.key, strength: $0.value.values.map(abs).max() ?? 0.0) }
            .sorted { $0.strength < $1.strength }
        for entry in sortedByWeakest.prefix(excess) {
            trigramWeights.removeValue(forKey: entry.key)
        }
    }

    private nonisolated static func commonLeadingLetterPrefix(_ a: String, _ b: String, maxLength: Int) -> String {
        var result: [Character] = []
        result.reserveCapacity(min(maxLength, min(a.count, b.count)))
        for (chA, chB) in zip(a, b) {
            guard chA == chB, chA.isLetter, result.count < maxLength else { break }
            result.append(chA)
        }
        return String(result)
    }

    private func normalize(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func persist() {
        defaults.set(Array(permanentIgnoredWords).sorted(), forKey: Keys.permanentIgnoredWords)
        defaults.set(undoCounts, forKey: Keys.undoCounts)
        defaults.set(manualConvertCounts, forKey: Keys.manualConvertCounts)
        let encodedRules = learnedSwitchRules.mapValues(\.rawValue)
        defaults.set(encodedRules, forKey: Keys.learnedSwitchRules)
        defaults.set(Array(learnedProtectedSuffixes).sorted(), forKey: Keys.learnedProtectedSuffixes)
        let encodedSuffixStems = suffixObservedStems.mapValues { Array($0).sorted() }
        defaults.set(encodedSuffixStems, forKey: Keys.suffixObservedStems)
        defaults.set(Array(learnedProtectedPrefixes).sorted(), forKey: Keys.learnedProtectedPrefixes)
        defaults.set(Array(recentUndoneStems).sorted(), forKey: Keys.recentUndoneStems)
        if trigramWeightsChanged {
            let encodedWeights = trigramWeights.mapValues { weights in
                Dictionary(uniqueKeysWithValues: weights.map { ($0.key.rawValue, $0.value) })
            }
            defaults.set(encodedWeights, forKey: Keys.trigramWeights)
            trigramWeightsChanged = false
        }
        defaults.set(perAppMarginBonus, forKey: Keys.perAppMarginBonus)
    }
}
