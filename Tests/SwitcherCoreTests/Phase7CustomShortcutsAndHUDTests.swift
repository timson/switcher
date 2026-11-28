import Foundation
import Testing
@testable import SwitcherCore

@Suite("Phase 7 — Custom Shortcut Recorder & Micro-HUD Settings")
struct Phase7CustomShortcutsAndHUDTests {
    @Test("CustomShortcut validates, formats macOS glyphs, and matches exact keyDown chords")
    func customShortcutMatchingAndFormatting() {
        let ctrlOptK = CustomShortcut(keyCode: 40, modifiers: [.control, .option])
        #expect(ctrlOptK.isValidGlobalHotkey)
        #expect(ctrlOptK.displayLabel == "⌃ ⌥ K")
        #expect(ctrlOptK.matchesKeyDown(keyCode: 40, modifiers: [.control, .option]))
        #expect(ctrlOptK.matchesKeyDown(keyCode: 40, modifiers: [.control, .option, .capsLock]))
        #expect(!ctrlOptK.matchesKeyDown(keyCode: 40, modifiers: [.control, .option, .shift]))
        #expect(!ctrlOptK.matchesKeyDown(keyCode: 0, modifiers: [.control, .option]))

        // Function key without modifiers is valid as a global hotkey.
        let f18 = CustomShortcut(keyCode: 79, modifiers: [])
        #expect(f18.isValidGlobalHotkey)
        #expect(f18.displayLabel == "F18")
        #expect(f18.matchesKeyDown(keyCode: 79, modifiers: []))

        // Plain letter or Shift+letter without Cmd/Ctrl/Opt is rejected as unsafe for global capture.
        let plainA = CustomShortcut(keyCode: 0, modifiers: [])
        let shiftA = CustomShortcut(keyCode: 0, modifiers: [.shift])
        #expect(!plainA.isValidGlobalHotkey)
        #expect(!shiftA.isValidGlobalHotkey)
    }

    @Test("AppSettings and DotfilesConfigStore persist custom shortcuts and Micro-HUD settings")
    @MainActor
    func customShortcutsAndHUDPersistence() throws {
        let suiteA = "switcher.tests.p7A.\(UUID().uuidString)"
        let suiteB = "switcher.tests.p7B.\(UUID().uuidString)"
        let defaultsA = UserDefaults(suiteName: suiteA)!
        let defaultsB = UserDefaults(suiteName: suiteB)!
        defer {
            defaultsA.removePersistentDomain(forName: suiteA)
            defaultsB.removePersistentDomain(forName: suiteB)
        }

        let settingsA = AppSettings(defaults: defaultsA)
        let customCycle = CustomShortcut(keyCode: 48, modifiers: [.option]) // ⌥ Tab
        let customConvert = CustomShortcut(keyCode: 79, modifiers: [])     // F18
        settingsA.customCycleShortcut = customCycle
        settingsA.customConvertShortcut = customConvert
        settingsA.showMicroHUD = true
        settingsA.microHUDPosition = .nearCursor
        settingsA.showLanguageFlags = false

        #expect(SupportedLanguage.english.formattedBadge(showFlag: true) == "🇺🇸 EN")
        #expect(SupportedLanguage.russian.formattedBadge(showFlag: true) == "🇷🇺 RU")
        #expect(SupportedLanguage.hebrew.formattedBadge(showFlag: true) == "🇮🇱 HE")
        #expect(SupportedLanguage.english.formattedBadge(showFlag: false) == "EN")

        #expect(settingsA.effectiveCycleHotkeyLabel == "⌥ Tab")
        #expect(settingsA.effectiveConvertHotkeyLabel == "F18")

        // Verify persistence via UserDefaults reload.
        let reloaded = AppSettings(defaults: defaultsA)
        #expect(reloaded.customCycleShortcut == customCycle)
        #expect(reloaded.customConvertShortcut == customConvert)
        #expect(reloaded.microHUDPosition == .nearCursor)

        // Verify round-trip via DotfilesConfigStore JSON.
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("switcher-p7-\(UUID().uuidString)")
            .appendingPathComponent("config.json")
        defer { try? FileManager.default.removeItem(at: tempFile.deletingLastPathComponent()) }

        let store = DotfilesConfigStore(configURL: tempFile)
        let snap = DotfilesConfigStore.capture(
            settings: settingsA,
            exclusions: AppExclusionManager(defaults: defaultsA),
            adaptiveLearner: AdaptiveLearningStore(defaults: defaultsA)
        )
        try store.write(snap)

        let loadedConfig = try store.read()
        let settingsB = AppSettings(defaults: defaultsB)
        DotfilesConfigStore.apply(
            loadedConfig,
            to: settingsB,
            exclusions: AppExclusionManager(defaults: defaultsB),
            adaptiveLearner: AdaptiveLearningStore(defaults: defaultsB)
        )
        #expect(settingsB.customCycleShortcut == customCycle)
        #expect(settingsB.customConvertShortcut == customConvert)
        #expect(settingsB.showMicroHUD == true)
        #expect(settingsB.microHUDPosition == .nearCursor)
        #expect(settingsB.showLanguageFlags == false)
    }
}
