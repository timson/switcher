import Foundation
import Testing
@testable import SwitcherCore

/// Thread-safe spy `LinguisticOracle` that records every `assess` invocation including `checkTypoShield`.
private final class CountingLinguisticOracleSpy: LinguisticOracle, @unchecked Sendable {
    struct Call: Sendable, Equatable {
        let word: String
        let language: SupportedLanguage
        let checkTypoShield: Bool
    }

    private let lock = NSLock()
    private var recordedCalls: [Call] = []

    let knownWords: [SupportedLanguage: Set<String>]
    let closeTypos: [SupportedLanguage: Set<String>]
    let mlScores: [SupportedLanguage: Double]

    init(
        knownWords: [SupportedLanguage: Set<String>] = [:],
        closeTypos: [SupportedLanguage: Set<String>] = [:],
        mlScores: [SupportedLanguage: Double] = [:]
    ) {
        self.knownWords = knownWords
        self.closeTypos = closeTypos
        self.mlScores = mlScores
    }

    var calls: [Call] {
        lock.lock()
        defer { lock.unlock() }
        return recordedCalls
    }

    var typoShieldCalls: [Call] {
        calls.filter(\.checkTypoShield)
    }

    func reset() {
        lock.lock()
        recordedCalls.removeAll()
        lock.unlock()
    }

    func assess(
        word: String,
        language: SupportedLanguage,
        recentContext: [String],
        checkTypoShield: Bool
    ) -> OracleAssessment {
        let lower = word.lowercased()
        lock.lock()
        recordedCalls.append(Call(word: lower, language: language, checkTypoShield: checkTypoShield))
        lock.unlock()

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

@Suite("Performance & Input Latency Invariants")
struct PerformanceAndLatencyTests {
    private static let usCharToKeyCode: [Character: UInt16] = [
        "q": 12, "w": 13, "e": 14, "r": 15, "t": 17, "y": 16, "u": 32, "i": 34, "o": 31, "p": 35,
        "[": 33, "]": 30, "\\": 42,
        "a": 0, "s": 1, "d": 2, "f": 3, "g": 5, "h": 4, "j": 38, "k": 40, "l": 37, ";": 41, "'": 39,
        "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "n": 45, "m": 46, ",": 43, ".": 47, "/": 44
    ]

    private let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)

    private func makeWord(usKeys: String, activeLanguage: SupportedLanguage = .english) -> CommittedWord {
        let entries: [KeystrokeEntry] = usKeys.map { ch in
            let lower = Character(ch.lowercased())
            let code = Self.usCharToKeyCode[lower] ?? 0
            let single = KeystrokeEntry(keyCode: code, modifiers: ch.isUppercase ? [.shift] : [], character: String(ch))
            let produced = mapper.project([single], to: activeLanguage)
            return KeystrokeEntry(keyCode: code, modifiers: ch.isUppercase ? [.shift] : [], character: produced)
        }
        return CommittedWord(entries: entries, reason: .space, activeLanguage: activeLanguage)
    }

    @Test("Curated dictionary words skip oracle completely and dictionary switches never invoke Typo Shield")
    func curatedFastPathAndLazyTypoShieldForDictionaryWords() {
        let spy = CountingLinguisticOracleSpy(
            knownWords: [.russian: ["модель"]],
            closeTypos: [.english: ["ghbdtn", "vjltkm"]]
        )
        let detector = LanguageDetector(oracle: spy)
        let config = DetectionConfig(minimumWordLength: 3, sensitivity: .balanced, useOnDeviceAI: true, enableTypoShield: true)

        // 1. Curated dictionary word in active layout ("hello") makes 0 oracle.assess calls.
        let hello = makeWord(usKeys: "hello", activeLanguage: .english)
        let helloDecision = detector.evaluate(
            committedWord: hello,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: config
        )
        #expect(helloDecision.targetLanguage == nil)
        #expect(spy.calls.isEmpty)

        // 2. Mistyped curated Russian word ("ghbdtn" -> "привет") skips oracle for the curated RU candidate
        // and NEVER calls oracle.assess with checkTypoShield == true.
        spy.reset()
        let privet = makeWord(usKeys: "ghbdtn", activeLanguage: .english)
        let privetDecision = detector.evaluate(
            committedWord: privet,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: config
        )
        #expect(privetDecision.action == .switchTo(.russian))
        #expect(spy.typoShieldCalls.isEmpty)
        #expect(!spy.calls.contains(where: { $0.language == .russian }))

        // 3. Mistyped system-dictionary Russian word ("vjltkm" -> "модель") NEVER calls checkTypoShield == true.
        spy.reset()
        let model = makeWord(usKeys: "vjltkm", activeLanguage: .english)
        let modelDecision = detector.evaluate(
            committedWord: model,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: config
        )
        #expect(modelDecision.action == .switchTo(.russian))
        #expect(spy.typoShieldCalls.isEmpty)
    }

    @Test("Out-of-dictionary words that fail structural validity or margin never invoke Typo Shield")
    func outOfDictionaryWordsDoNotTriggerTypoShield() {
        let spy = CountingLinguisticOracleSpy(
            closeTypos: [.english: ["qwen", "kubernetes"]]
        )
        let detector = LanguageDetector(oracle: spy)
        let config = DetectionConfig(minimumWordLength: 3, sensitivity: .balanced, useOnDeviceAI: true, enableTypoShield: true)

        for token in ["qwen", "kubernetes"] {
            spy.reset()
            let word = makeWord(usKeys: token, activeLanguage: .english)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .english,
                candidateLanguages: [.english, .russian],
                mapper: mapper,
                config: config
            )
            #expect(decision.targetLanguage == nil, "Expected keepCurrent for '\(token)'")
            #expect(spy.typoShieldCalls.isEmpty, "Typo shield should not run for '\(token)'")
        }
    }

    @Test("Lazy Typo Shield invokes checkTypoShield exactly once right before a non-dictionary n-gram switch")
    func lazyTypoShieldBlocksFalseNonDictionarySwitch() {
        let spy = CountingLinguisticOracleSpy(
            closeTypos: [.english: ["trfgr"]]
        )
        let detector = LanguageDetector(oracle: spy)
        let word = makeWord(usKeys: "trfgr", activeLanguage: .english)

        let decision = detector.evaluate(
            committedWord: word,
            currentLanguage: .english,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: mapper,
            config: DetectionConfig(minimumWordLength: 3, sensitivity: .aggressive, useOnDeviceAI: true, enableTypoShield: true)
        )

        #expect(decision.targetLanguage == nil)
        #expect(spy.typoShieldCalls.count == 1)
        #expect(spy.typoShieldCalls.first == .init(word: "trfgr", language: .english, checkTypoShield: true))
        #expect(decision.winningCandidate?.isTypoProtected == true)
        #expect(decision.winningCandidate?.note == "Close typo (protected)")
        #expect(decision.candidates.first(where: { $0.language == .english })?.isTypoProtected == true)
    }

    @Test("AppleLinguisticOracle caches NLLanguageRecognizer phrase hypotheses and warms up safely under concurrency")
    func oracleMLPhraseCachingAndConcurrentWarmUp() async {
        let oracle = AppleLinguisticOracle()

        // Concurrent warmUp + assess from multiple detached tasks must not race or crash.
        await withTaskGroup(of: OracleAssessment.self) { group in
            group.addTask {
                oracle.warmUp()
                return .empty
            }
            for lang in [SupportedLanguage.english, .german, .french, .spanish, .polish] {
                group.addTask {
                    oracle.assess(word: "kubernetes", language: lang, recentContext: [], checkTypoShield: false)
                }
            }
            for await _ in group {}
        }

        // Fresh phrase across 5 Latin-script candidate languages should invoke NLLanguageRecognizer ONCE.
        let beforeCount = oracle.mlRecognizerEvaluationCount
        let phraseWord = "microservice"
        for lang in [SupportedLanguage.english, .german, .french, .spanish, .polish] {
            _ = oracle.assess(word: phraseWord, language: lang, recentContext: [], checkTypoShield: false)
        }
        let afterFirstPass = oracle.mlRecognizerEvaluationCount
        #expect(afterFirstPass - beforeCount == 1)

        // Repeating calls for the same phrase must incur 0 additional NLLanguageRecognizer runs.
        for lang in [SupportedLanguage.english, .german, .french] {
            _ = oracle.assess(word: phraseWord, language: lang, recentContext: [], checkTypoShield: false)
        }
        #expect(oracle.mlRecognizerEvaluationCount == afterFirstPass)
    }

    @Test("FocusContextInspector executes cleanly off MainActor on a background queue within 100ms")
    func focusContextInspectorRunsOffMainActor() async {
        let inspector = FocusContextInspector()
        let queue = DispatchQueue(label: "com.switcher.tests.focus-inspector", qos: .userInitiated)
        let queueResult: (FocusedContextKind, Double, Bool) = await withCheckedContinuation { continuation in
            queue.async {
                let wasMainThread = Thread.isMainThread
                let start = CFAbsoluteTimeGetCurrent()
                let context = inspector.inspectFocusedContext()
                let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                continuation.resume(returning: (context, elapsedMs, wasMainThread))
            }
        }

        #expect(!queueResult.2, "Expected inspectFocusedContext to execute off the main thread")
        #expect(queueResult.1 < 100.0, "Expected inspectFocusedContext to return in < 100ms, took \(queueResult.1)ms")

        // Also verify direct invocation from a detached Swift Concurrency task without MainActor isolation.
        let detachedElapsedMs = await Task.detached(priority: .userInitiated) { () -> Double in
            let start = CFAbsoluteTimeGetCurrent()
            _ = inspector.inspectFocusedContext()
            return (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        }.value
        #expect(detachedElapsedMs < 100.0, "Expected detached inspectFocusedContext to return in < 100ms, took \(detachedElapsedMs)ms")
    }
}
