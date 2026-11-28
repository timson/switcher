import Foundation
import Testing
@testable import SwitcherCore

@Suite("Phase 5 — Per-App Language Policies, DevOps Shield & Multi-Language")
struct Phase5PowerUserAndPerAppTests {
    @Test("Default Terminal policy forces English on focus and excludes Hebrew")
    @MainActor
    func terminalForcesEnglishAndExcludesHebrew() {
        let suiteName = "switcher.tests.perapp.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = AppExclusionManager(defaults: defaults)
        let installed: [SupportedLanguage] = [.english, .russian, .hebrew]

        // Inside Terminal: Force EN on focus + Hebrew excluded from cycling!
        manager.updateFrontmostApplication(bundleIdentifier: "com.apple.Terminal", localizedName: "Terminal")
        #expect(manager.frontmostSwitchMode == .forceEnglishOnFocus)
        #expect(manager.isFrontmostAppExcluded)
        let terminalCycle = manager.effectiveCycleLanguages(globalCycle: installed, installed: installed)
        #expect(terminalCycle == [.english, .russian])
        #expect(!terminalCycle.contains(.hebrew))

        // Inside Notes: normal auto-switch + all global cycle languages available,
        // while default auto-switch runs strictly EN <-> RU.
        manager.updateFrontmostApplication(bundleIdentifier: "com.apple.Notes", localizedName: "Notes")
        #expect(manager.frontmostSwitchMode == .autoSwitch)
        #expect(!manager.isFrontmostAppExcluded)
        #expect(manager.effectiveCycleLanguages(globalCycle: installed, installed: installed) == [.english, .russian, .hebrew])
        #expect(manager.effectiveAutoSwitchLanguages(globalAutoSwitch: SupportedLanguage.defaultAutoSwitchLanguages, installed: installed) == [.english, .russian])

        // Switching Terminal to `Force EN + Auto-Switch` keeps Force EN on focus
        // while allowing EN <-> RU auto-switching (e.g., for Gemini/Codex CLI Russian prompts) and still excluding HE.
        manager.updateFrontmostApplication(bundleIdentifier: "com.apple.Terminal", localizedName: "Terminal")
        manager.setRuleMode(bundleIdentifier: "com.apple.Terminal", mode: .forceEnglishWithAutoSwitch)
        #expect(manager.frontmostSwitchMode.forcesEnglishOnFocus)
        #expect(!manager.isFrontmostAppExcluded)
        #expect(manager.effectiveAutoSwitchLanguages(globalAutoSwitch: [.english, .russian, .hebrew], installed: installed) == [.english, .russian])

        // Per-app customization: restrict Terminal strictly to English only.
        manager.toggleLanguage(.russian, for: "com.apple.Terminal", availablePool: installed)
        #expect(manager.effectiveCycleLanguages(globalCycle: installed, installed: installed) == [.english])
    }

    @Test("AppSettings separates global Cycle languages from Auto-Switch languages (EN + RU default)")
    @MainActor
    func separateCycleAndAutoSwitchDefaults() {
        let suiteName = "switcher.tests.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        #expect(settings.cycleLanguages == [.english, .russian, .hebrew])
        #expect(settings.autoSwitchLanguages == [.english, .russian])
        #expect(!settings.isAutoSwitchLanguageEnabled(.hebrew))

        // Enabling Hebrew for auto-switch adds it cleanly.
        settings.setAutoSwitchLanguage(.hebrew, enabled: true)
        #expect(settings.isAutoSwitchLanguageEnabled(.hebrew))
        #expect(settings.autoSwitchLanguages == [.english, .russian, .hebrew])
    }

    @Test("DevOps & CLI pattern shield protects commands, flags, kebab-case, key=value, and inline backticks")
    func devOpsShieldProtectsTechnicalTokens() {
        let detector = LanguageDetector()
        let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)

        let devOpsTokens = [
            "kubectl",
            "terraform",
            "systemctl",
            "kube-system",
            "my-service-prod",
            "--namespace",
            "-rf",
            "env=prod",
            "std::vector",
            "foo->bar",
            "`git`"
        ]

        for token in devOpsTokens {
            let entries = token.map { KeystrokeEntry(keyCode: 0, modifiers: [], character: String($0)) }
            let word = CommittedWord(entries: entries, reason: .space, activeLanguage: .english)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .english,
                candidateLanguages: [.english, .russian],
                mapper: mapper
            )
            #expect(decision.targetLanguage == nil, "Expected DevOps shield to protect '\(token)', got \(decision)")
        }
    }

    @Test("KeycodeLayoutMapper converts highlighted multi-word sentences across layouts")
    func multiWordSelectionConversion() {
        let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)

        let convertedRu = mapper.convertText("Ghbdtn rfr ltkf", from: .english, to: .russian)
        #expect(convertedRu == "Привет как дела")

        let convertedEn = mapper.convertText("Руддщ цщкдв", from: .russian, to: .english)
        #expect(convertedEn == "Hello world")

        let convertedHe = mapper.convertText("Akuo ,usv", from: .english, to: .hebrew)
        #expect(convertedHe == "שלום תודה")
    }
}
