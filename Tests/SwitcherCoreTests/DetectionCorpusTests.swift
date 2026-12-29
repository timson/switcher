import Testing
@testable import SwitcherCore

/// Fixed, literal input/output pairs keep the expected spelling independent of the projection.
/// Static layouts and a null oracle make the corpus reproducible across macOS dictionaries.
@Suite("Bilingual detection corpus")
struct DetectionCorpusTests {
    private let detector = LanguageDetector(oracle: NullLinguisticOracle())
    private let mapper = KeycodeLayoutMapper.staticDefault()

    private func evaluate(
        _ typed: String,
        from source: SupportedLanguage,
        pairedWith other: SupportedLanguage,
        searchField: Bool
    ) throws -> DetectionDecision {
        let profile = StaticLayoutProfile.defaultProfile(for: source)
        let entries = try typed.map { character in
            let shifted = character.isUppercase
            let code = try #require((UInt16(0)...50).first {
                profile.character(forKeyCode: $0, shifted: shifted) == String(character)
            }, "Missing \(source.badge) key for '\(character)' in '\(typed)'")
            return KeystrokeEntry(keyCode: code, modifiers: shifted ? [.shift] : [], character: String(character))
        }
        return detector.evaluate(
            committedWord: CommittedWord(entries: entries, reason: .space, activeLanguage: source),
            currentLanguage: source,
            candidateLanguages: [source, other],
            mapper: mapper,
            config: DetectionConfig(requireDictionaryMatch: searchField)
        )
    }

    @Test("False switches on natural words, identifiers and URLs")
    func falseSwitches() throws {
        let groups: [(SupportedLanguage, SupportedLanguage, [String])] = [
            (.english, .russian, ["morning", "bicycle", "coffee", "don't", "project.", "server42",
                                  "readFile", "notes.md", "docs.example.org", "example.org/path"]),
            (.russian, .english, ["сегодня", "семья", "архив", "город", "письмо", "дом2",
                                  "версия3", "Москва24", "Су-27", "проект-2026"]),
            (.english, .hebrew, ["family", "tomorrow", "desk", "release7", "news.co.il"]),
            (.hebrew, .english, ["תודה", "משפחה", "עבודה", "מחר", "שלום123", "דירה34"])
        ]
        for (source, other, tokens) in groups {
            for token in tokens {
                for search in [false, true] {
                    let decision = try evaluate(token, from: source, pairedWith: other, searchField: search)
                    #expect(decision.targetLanguage == nil,
                            "False switch on '\(token)' (\(source.badge), search=\(search)): \(decision.action)")
                }
            }
        }
        let guarded = try evaluate("ghjuhfvvbhjdfybt", from: .english, pairedWith: .russian, searchField: true)
        #expect(guarded.targetLanguage == nil, "False switch on an unconfirmed search term")
    }

    @Test("Missed corrections and wrong replacements in bilingual text and search fields")
    func missedCorrections() throws {
        let groups: [(SupportedLanguage, SupportedLanguage, [(String, String)])] = [
            (.english, .russian, [("ghbdtn,", "привет,"), ("dcnhtxf", "встреча"), ("ghjtrn", "проект")]),
            (.russian, .english, [("сщаауу", "coffee"), ("ьууештп", "meeting"), ("ыукмук", "server"),
                                  ("пзе-4", "gpt-4"), ("л8ы", "k8s"), ("штеуктфдювум", "internal.dev")]),
            (.english, .hebrew, [("akuo", "שלום"), (",usv", "תודה"), ("vhuo", "היום")]),
            (.hebrew, .english, [("יקךךם", "hello"), ("םככןבק", "office")])
        ]
        for (source, target, pairs) in groups {
            for (typed, expected) in pairs {
                for search in [false, true] {
                    let decision = try evaluate(typed, from: source, pairedWith: target, searchField: search)
                    #expect(decision.targetLanguage == target && decision.winningCandidate?.resolvedReplacementText == expected,
                            "Missed '\(typed)' → '\(expected)' (search=\(search)): \(decision.action), got '\(decision.winningCandidate?.resolvedReplacementText ?? "")'")
                }
            }
        }
        let prose = try evaluate("ghjuhfvvbhjdfybt", from: .english, pairedWith: .russian, searchField: false)
        #expect(prose.targetLanguage == .russian && prose.winningCandidate?.resolvedReplacementText == "программирование",
                "Missed a non-dictionary word in ordinary text")
    }
}
