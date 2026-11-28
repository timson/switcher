import Foundation
import Testing
@testable import SwitcherCore

@Suite("Phase 6 — Launcher/URL Bar Detection, Dotfiles Config & CLI")
struct Phase6LaunchersDotfilesCLITests {
    @Test("FocusContextInspector classifies Spotlight, Raycast, Alfred, AXSearchField, and browser URL bars")
    func focusContextClassification() {
        let spotlight = FocusContextInspector.classify(
            ownerBundleID: "com.apple.Spotlight",
            ownerAppName: "Spotlight",
            role: "AXTextField",
            subrole: "AXSearchField",
            identifier: nil,
            description: nil,
            roleDescription: nil,
            placeholder: nil
        )
        #expect(spotlight == .launcher(appName: "Spotlight", bundleID: "com.apple.Spotlight"))
        #expect(spotlight.prefersEnglish)

        let raycast = FocusContextInspector.classify(
            ownerBundleID: "com.raycast.macos",
            ownerAppName: "Raycast",
            role: "AXTextField",
            subrole: nil,
            identifier: nil,
            description: nil,
            roleDescription: nil,
            placeholder: nil
        )
        #expect(raycast.prefersEnglish)

        let searchField = FocusContextInspector.classify(
            ownerBundleID: "com.apple.Notes",
            ownerAppName: "Notes",
            role: "AXTextField",
            subrole: "AXSearchField",
            identifier: nil,
            description: nil,
            roleDescription: nil,
            placeholder: nil
        )
        #expect(searchField == .searchOrURLField(detail: "Search Field"))

        let chromeURL = FocusContextInspector.classify(
            ownerBundleID: "com.google.Chrome",
            ownerAppName: "Google Chrome",
            role: "AXTextField",
            subrole: nil,
            identifier: nil,
            description: "Address and search bar",
            roleDescription: "text field",
            placeholder: nil
        )
        #expect(chromeURL == .searchOrURLField(detail: "URL Bar"))

        let safariURL = FocusContextInspector.classify(
            ownerBundleID: "com.apple.Safari",
            ownerAppName: "Safari",
            role: "AXTextField",
            subrole: nil,
            identifier: "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD",
            description: nil,
            roleDescription: nil,
            placeholder: nil
        )
        #expect(safariURL == .searchOrURLField(detail: "URL Bar"))

        let normalBody = FocusContextInspector.classify(
            ownerBundleID: "com.apple.Notes",
            ownerAppName: "Notes",
            role: "AXTextArea",
            subrole: nil,
            identifier: nil,
            description: "Note Body",
            roleDescription: "text area",
            placeholder: nil
        )
        #expect(normalBody == .normal)
        #expect(!normalBody.prefersEnglish)
    }

    @Test("DotfilesConfigStore respects XDG_CONFIG_HOME and round-trips settings, policies, and learned words")
    @MainActor
    func dotfilesConfigRoundTrip() throws {
        let customXDG = DotfilesConfigStore.defaultConfigURL(
            environment: ["XDG_CONFIG_HOME": "/tmp/my-xdg"],
            homeDirectory: URL(fileURLWithPath: "/Users/example")
        )
        #expect(customXDG.path == "/tmp/my-xdg/switcher/config.json")

        let defaultHome = DotfilesConfigStore.defaultConfigURL(
            environment: [:],
            homeDirectory: URL(fileURLWithPath: "/Users/example")
        )
        #expect(defaultHome.path == "/Users/example/.config/switcher/config.json")

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("switcher-test-\(UUID().uuidString)")
            .appendingPathComponent("config.json")
        defer { try? FileManager.default.removeItem(at: tempFile.deletingLastPathComponent()) }

        let suiteA = "switcher.tests.dotfilesA.\(UUID().uuidString)"
        let suiteB = "switcher.tests.dotfilesB.\(UUID().uuidString)"
        let defaultsA = UserDefaults(suiteName: suiteA)!
        let defaultsB = UserDefaults(suiteName: suiteB)!
        defer {
            defaultsA.removePersistentDomain(forName: suiteA)
            defaultsB.removePersistentDomain(forName: suiteB)
        }

        let settingsA = AppSettings(defaults: defaultsA)
        settingsA.cycleHotkey = .doubleTapShift
        settingsA.autoSwitchLanguages = [.english, .russian]
        settingsA.autoEnglishInLaunchersAndSearch = true

        let exclusionsA = AppExclusionManager(defaults: defaultsA)
        exclusionsA.setRuleMode(bundleIdentifier: "com.apple.Terminal", mode: .forceEnglishWithAutoSwitch)

        let learnerA = AdaptiveLearningStore(defaults: defaultsA)
        learnerA.addPermanentIgnoredWord("MyStartup")

        let store = DotfilesConfigStore(configURL: tempFile)
        let exported = DotfilesConfigStore.capture(settings: settingsA, exclusions: exclusionsA, adaptiveLearner: learnerA)
        try store.write(exported)
        #expect(store.exists)

        let loaded = try store.read()
        let settingsB = AppSettings(defaults: defaultsB)
        let exclusionsB = AppExclusionManager(defaults: defaultsB)
        let learnerB = AdaptiveLearningStore(defaults: defaultsB)
        DotfilesConfigStore.apply(loaded, to: settingsB, exclusions: exclusionsB, adaptiveLearner: learnerB)

        #expect(settingsB.cycleHotkey == .doubleTapShift)
        #expect(settingsB.autoSwitchLanguages == [.english, .russian])
        #expect(exclusionsB.activeRule(for: "com.apple.Terminal")?.mode == .forceEnglishWithAutoSwitch)
        #expect(learnerB.permanentIgnoredWords.contains("mystartup"))
    }

    @Test("SwitcherCLICommand parses CLI subcommands and ignores macOS GUI launch flags")
    func cliCommandParsing() {
        #expect(!SwitcherCLICommand.isCLIInvocation(arguments: []))
        #expect(!SwitcherCLICommand.isCLIInvocation(arguments: ["-psn_0_123456"]))
        #expect(SwitcherCLICommand.isCLIInvocation(arguments: ["status", "--json"]))
        #expect(SwitcherCLICommand.isCLIInvocation(arguments: ["doctor"]))

        #expect(SwitcherCLICommand.parse(arguments: ["status"]) == .status(json: false))
        #expect(SwitcherCLICommand.parse(arguments: ["status", "--json"]) == .status(json: true))
        #expect(SwitcherCLICommand.parse(arguments: ["set", "ru"]) == .setLanguage(.russian))
        #expect(SwitcherCLICommand.parse(arguments: ["cycle"]) == .cycle)
        #expect(SwitcherCLICommand.parse(arguments: ["pause"]) == .pause)
        #expect(SwitcherCLICommand.parse(arguments: ["resume"]) == .resume)
        #expect(SwitcherCLICommand.parse(arguments: ["toggle-pause"]) == .togglePause)
        #expect(SwitcherCLICommand.parse(arguments: ["doctor"]) == .doctor)
        #expect(SwitcherCLICommand.parse(arguments: ["config", "path"]) == .configPath)
        #expect(SwitcherCLICommand.parse(arguments: ["config", "export", "~/dots.json"]) == .configExport(path: "~/dots.json"))
        #expect(SwitcherCLICommand.parse(arguments: ["config", "import"]) == .configImport(path: nil))
    }
}
