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
        #expect(!SwitcherCLICommand.isCLIInvocation(arguments: ["-NSDocumentRevisionsDebugMode", "YES"]))
        #expect(!SwitcherCLICommand.isCLIInvocation(arguments: ["-ApplePersistenceIgnoreState", "YES"]))
        #expect(SwitcherCLICommand.isCLIInvocation(arguments: ["toggle"]))
        #expect(SwitcherCLICommand.parse(arguments: ["toggle"]) == .togglePause)
        #expect(SwitcherCLICommand.isCLIInvocation(arguments: ["misspelled-command"]))
        #expect(SwitcherCLICommand.parse(arguments: ["-psn_0_123456", "version"]) == .version)
        #expect(SwitcherCLICommand.parse(arguments: ["-ApplePersistenceIgnoreState", "YES", "status"]) == .status(json: false))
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

    @Test("Custom CLI import hands off the validated snapshot once without re-reading either file")
    @MainActor
    func customImportHandoff() throws {
        let suite = "switcher.tests.import.\(UUID().uuidString)"
        let cli = try #require(UserDefaults(suiteName: suite))
        let app = try #require(UserDefaults(suiteName: suite))
        defer { cli.removePersistentDomain(forName: suite) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let synced = DotfilesConfigStore(configURL: directory.appendingPathComponent("config.json"))
        let custom = DotfilesConfigStore(configURL: directory.appendingPathComponent("custom.json"))
        let old = DotfilesConfigStore.capture(
            settings: AppSettings(defaults: cli),
            exclusions: AppExclusionManager(defaults: cli),
            adaptiveLearner: AdaptiveLearningStore(defaults: cli)
        )
        try synced.write(old)
        let previous = try DotfilesConfigStore.stageCLIImport(old, defaults: cli)
        var expected = old
        expected.settings.cycleHotkey = .doubleTapShift
        expected.adaptiveDictionary.permanentIgnoredWords = ["example"]
        try custom.write(expected)
        let revision = try DotfilesConfigStore.stageCLIImport(custom.read(), defaults: cli)
        try FileManager.default.removeItem(at: custom.configURL)
        #expect(try DotfilesConfigStore.pendingCLIImport(revision: previous, defaults: app) == nil)
        #expect(try DotfilesConfigStore.pendingCLIImport(revision: "/tmp/other.json", defaults: app) == nil)
        #expect(try DotfilesConfigStore.pendingCLIImport(revision: revision, defaults: app) == expected)
        #expect(try DotfilesConfigStore.pendingCLIImport(revision: revision, defaults: app) == nil)
        #expect(try synced.read() == old)
    }

    @Test("Invalid or unsupported dotfiles cannot replace settings or intercept plain letters")
    @MainActor
    func validateImport() throws {
        let suite = "switcher.tests.validation.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = DotfilesConfigStore(configURL: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var config = DotfilesConfigStore.capture(
            settings: AppSettings(defaults: defaults),
            exclusions: AppExclusionManager(defaults: defaults),
            adaptiveLearner: AdaptiveLearningStore(defaults: defaults)
        )
        config.schemaVersion = 999
        try store.write(config)
        #expect(throws: (any Error).self) { try store.read() }
        config.schemaVersion = 1
        config.settings.customCycleShortcut = CustomShortcut(keyCode: 0, modifiers: [])
        try store.write(config)
        #expect(throws: (any Error).self) { try store.read() }
    }

    @Test("Deliberately empty app policies and Auto languages survive import and restart")
    @MainActor
    func emptyListsPersist() throws {
        let suite = "switcher.tests.emptyLists.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let exclusions = AppExclusionManager(defaults: defaults)
        let learner = AdaptiveLearningStore(defaults: defaults)
        #expect(settings.autoSwitchLanguages == SupportedLanguage.defaultAutoSwitchLanguages)
        #expect(exclusions.rules == AppExclusionManager.defaultRules)
        try defaults.set(JSONEncoder().encode(exclusions.rules), forKey: "switcher.excludedApps.v1")

        var config = DotfilesConfigStore.capture(settings: settings, exclusions: exclusions, adaptiveLearner: learner)
        config.settings.autoSwitchLanguages = []
        config.appPolicies = []
        DotfilesConfigStore.apply(config, to: settings, exclusions: exclusions, adaptiveLearner: learner)
        #expect(settings.autoSwitchLanguages.isEmpty)
        #expect(exclusions.rules.isEmpty)
        #expect(AppSettings(defaults: defaults).autoSwitchLanguages.isEmpty)
        let restored = AppExclusionManager(defaults: defaults)
        #expect(restored.rules.isEmpty)
        #expect(restored.isExcluded(bundleIdentifier: "com.apple.Passwords"))
    }
}
