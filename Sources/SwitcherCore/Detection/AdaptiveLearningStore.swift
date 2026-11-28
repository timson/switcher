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

        public init(
            text: String,
            entries: [KeystrokeEntry],
            language: SupportedLanguage,
            wasValidInLanguage: Bool
        ) {
            self.text = text
            self.entries = entries
            self.language = language
            self.wasValidInLanguage = wasValidInLanguage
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
        wasValidInLanguage: Bool
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items.append(ContextItem(
            text: trimmed,
            entries: entries,
            language: language,
            wasValidInLanguage: wasValidInLanguage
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
}

/// Locally persisted adaptive learner that remembers user corrections & undos (100% offline):
/// - Undo once -> session ignore
/// - Undo twice (or explicit "Never switch") -> permanently learned never-switch word
/// - Manual Convert (`⌘⇧Z`) twice on the same mistyped token -> learned forced-switch preference
@MainActor
public final class AdaptiveLearningStore: ObservableObject {
    private enum Keys {
        static let permanentIgnoredWords = "switcher.adaptive.permanentIgnoredWords"
        static let undoCounts = "switcher.adaptive.undoCounts"
        static let learnedSwitchRules = "switcher.adaptive.learnedSwitchRules"
        static let manualConvertCounts = "switcher.adaptive.manualConvertCounts"
    }

    /// Words ignored only for the current app session.
    @Published public private(set) var sessionIgnoredWords: Set<String> = []

    /// Words permanently whitelisted (never auto-switched), persisted across launches.
    @Published public private(set) var permanentIgnoredWords: Set<String>

    /// Learned forced auto-switch mappings: lowercased raw typed token -> target language.
    @Published public private(set) var learnedSwitchRules: [String: SupportedLanguage]

    private var undoCounts: [String: Int]
    private var manualConvertCounts: [String: Int]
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
    }

    /// Union of session-ignored and permanently learned never-switch words.
    public var allIgnoredWords: Set<String> {
        sessionIgnoredWords.union(permanentIgnoredWords)
    }

    /// Records that the user undid an auto-switch for `word`.
    /// First undo ignores for the session; second undo permanently learns not to switch this word.
    @discardableResult
    public func recordUndo(for word: String) -> Bool {
        let normalized = normalize(word)
        guard !normalized.isEmpty else { return false }

        sessionIgnoredWords.insert(normalized)
        learnedSwitchRules.removeValue(forKey: normalized)

        let nextCount = (undoCounts[normalized] ?? 0) + 1
        undoCounts[normalized] = nextCount

        var promotedToPermanent = false
        if nextCount >= 2 {
            permanentIgnoredWords.insert(normalized)
            promotedToPermanent = true
        }
        persist()
        return promotedToPermanent
    }

    /// Explicitly adds a custom word to the permanent never-switch whitelist.
    public func addPermanentIgnoredWord(_ word: String) {
        let normalized = normalize(word)
        guard !normalized.isEmpty else { return }
        permanentIgnoredWords.insert(normalized)
        learnedSwitchRules.removeValue(forKey: normalized)
        persist()
    }

    /// Removes a word from the permanent never-switch whitelist.
    public func removePermanentIgnoredWord(_ word: String) {
        let normalized = normalize(word)
        permanentIgnoredWords.remove(normalized)
        sessionIgnoredWords.remove(normalized)
        undoCounts.removeValue(forKey: normalized)
        persist()
    }

    /// Records a manual conversion (`⌘⇧Z`) from `originalWord` to `targetLanguage`.
    /// Converting the same mistyped token twice teaches Switcher to auto-convert it automatically.
    @discardableResult
    public func recordManualConversion(from originalWord: String, to targetLanguage: SupportedLanguage) -> Bool {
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
        undoCounts.removeAll()
        manualConvertCounts.removeAll()
        persist()
    }

    /// Replaces persisted learned data (used when importing from `~/.config/switcher/config.json`).
    public func replaceAllLearnedData(
        permanentIgnoredWords: Set<String>,
        learnedSwitchRules: [String: SupportedLanguage]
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
        persist()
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
    }
}
