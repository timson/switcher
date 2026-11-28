import Foundation
import Testing
@testable import SwitcherCore

@Suite("Phase 3 — Exclusions, Hotkeys & Undo")
struct Phase3CorrectionAndExclusionTests {
    @Test("ExcludedAppRule matches exact and wildcard bundle identifiers")
    func excludedAppRuleMatching() {
        let terminal = ExcludedAppRule(bundleIdentifier: "com.apple.Terminal", displayName: "Terminal")
        #expect(terminal.matches(bundleIdentifier: "com.apple.Terminal"))
        #expect(terminal.matches(bundleIdentifier: "com.apple.terminal"))
        #expect(!terminal.matches(bundleIdentifier: "com.apple.Notes"))

        var disabled = terminal
        disabled.isEnabled = false
        #expect(!disabled.matches(bundleIdentifier: "com.apple.Terminal"))

        let jetbrains = ExcludedAppRule(bundleIdentifier: "com.jetbrains.*", displayName: "JetBrains IDEs")
        #expect(jetbrains.matches(bundleIdentifier: "com.jetbrains.intellij"))
        #expect(jetbrains.matches(bundleIdentifier: "com.jetbrains.pycharm"))
        #expect(!jetbrains.matches(bundleIdentifier: "com.jetbrainsfake.app"))
    }

    @Test("AppExclusionManager manages defaults, toggling, and ignores Switcher itself")
    @MainActor
    func appExclusionManagerBehavior() {
        let suiteName = "switcher.tests.exclusions.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = AppExclusionManager(defaults: defaults)
        #expect(manager.isExcluded(bundleIdentifier: "com.apple.Terminal"))
        #expect(manager.isExcluded(bundleIdentifier: "com.googlecode.iterm2"))
        #expect(manager.isExcluded(bundleIdentifier: "com.microsoft.VSCode"))
        #expect(manager.isExcluded(bundleIdentifier: "com.jetbrains.goland"))
        #expect(!manager.isExcluded(bundleIdentifier: "com.apple.Notes"))

        // Updating to a real app tracks it, while Switcher itself is ignored.
        manager.updateFrontmostApplication(bundleIdentifier: "com.apple.Notes", localizedName: "Notes")
        #expect(manager.frontmostBundleID == "com.apple.Notes")
        #expect(!manager.isFrontmostAppExcluded)

        manager.updateFrontmostApplication(bundleIdentifier: "com.switcher.app", localizedName: "Switcher")
        #expect(manager.frontmostBundleID == "com.apple.Notes")

        // Toggle exclusion for Notes on and back off.
        manager.toggleExclusionForFrontmostApp()
        #expect(manager.isFrontmostAppExcluded)
        manager.toggleExclusionForFrontmostApp()
        #expect(!manager.isFrontmostAppExcluded)
    }

    @Test("Convert Last Word and Undo Auto-Switch hotkeys match accurately")
    func phase3HotkeysMatching() {
        #expect(ConvertLastWordHotkeyPreset.commandShiftZ.matchesKeyDown(keyCode: 6, modifiers: [.command, .shift]))
        #expect(!ConvertLastWordHotkeyPreset.commandShiftZ.matchesKeyDown(keyCode: 6, modifiers: [.command]))
        #expect(ConvertLastWordHotkeyPreset.optionShiftSpace.matchesKeyDown(keyCode: 49, modifiers: [.option, .shift]))
        #expect(ConvertLastWordHotkeyPreset.pauseBreakF15.matchesKeyDown(keyCode: 113, modifiers: []))
        #expect(!ConvertLastWordHotkeyPreset.disabled.matchesKeyDown(keyCode: 6, modifiers: [.command, .shift]))

        #expect(UndoAutoSwitchHotkeyPreset.controlOptionZ.matchesKeyDown(keyCode: 6, modifiers: [.control, .option]))
        #expect(UndoAutoSwitchHotkeyPreset.commandOptionZ.matchesKeyDown(keyCode: 6, modifiers: [.command, .option]))
        #expect(!UndoAutoSwitchHotkeyPreset.disabled.matchesKeyDown(keyCode: 6, modifiers: [.control, .option]))
    }

    @Test("LastCorrectionRecord computes replaceable character count including boundary")
    func lastCorrectionReplaceableCount() {
        let spaceBoundary = BoundaryKeystroke(keyCode: 49, modifiers: [], character: " ", reason: .space)
        let newlineBoundary = BoundaryKeystroke(keyCode: 36, modifiers: [], character: "\r", reason: .newline)
        let punctBoundary = BoundaryKeystroke(keyCode: 18, modifiers: [.shift], character: "!", reason: .punctuation)

        let recSpace = LastCorrectionRecord(
            originalEntries: [],
            originalText: "ghbdtn",
            originalLanguage: .english,
            convertedText: "привет",
            targetLanguage: .russian,
            trailingBoundary: spaceBoundary,
            wasAutomatic: true
        )
        #expect(recSpace.replaceableCharacterCount == 7)

        let recNewline = LastCorrectionRecord(
            originalEntries: [],
            originalText: "ghbdtn",
            originalLanguage: .english,
            convertedText: "привет",
            targetLanguage: .russian,
            trailingBoundary: newlineBoundary,
            wasAutomatic: true
        )
        #expect(recNewline.replaceableCharacterCount == 6)

        let recPunct = LastCorrectionRecord(
            originalEntries: [],
            originalText: "ghbdtn",
            originalLanguage: .english,
            convertedText: "привет",
            targetLanguage: .russian,
            trailingBoundary: punctBoundary,
            wasAutomatic: true
        )
        #expect(recPunct.replaceableCharacterCount == 7)
    }

    @Test("Session ignored words suppress re-switching and manual target suggestion works")
    func sessionIgnoredWordsAndManualTargetSuggestion() {
        let detector = LanguageDetector()
        let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)
        let entries: [KeystrokeEntry] = [
            KeystrokeEntry(keyCode: 5, modifiers: [], character: "g"),
            KeystrokeEntry(keyCode: 4, modifiers: [], character: "h"),
            KeystrokeEntry(keyCode: 11, modifiers: [], character: "b"),
            KeystrokeEntry(keyCode: 2, modifiers: [], character: "d"),
            KeystrokeEntry(keyCode: 17, modifiers: [], character: "t"),
            KeystrokeEntry(keyCode: 45, modifiers: [], character: "n")
        ]
        let word = CommittedWord(entries: entries, reason: .space, activeLanguage: .english)

        // Normally switches to Russian.
        let normal = detector.evaluate(
            committedWord: word,
            currentLanguage: .english,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: mapper
        )
        #expect(normal.action == .switchTo(.russian))

        // After Undo adds "ghbdtn" to sessionIgnoredWords, auto-switch stays on EN.
        let ignored = detector.evaluate(
            committedWord: word,
            currentLanguage: .english,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: mapper,
            ignoredWords: ["ghbdtn"]
        )
        #expect(ignored.targetLanguage == nil)

        // Manual Convert Last Word still suggests Russian cleanly.
        let manualTarget = detector.suggestManualTargetLanguage(
            entries: entries,
            currentLanguage: .english,
            candidateLanguages: SupportedLanguage.allCases,
            mapper: mapper
        )
        #expect(manualTarget == .russian)
    }
}
