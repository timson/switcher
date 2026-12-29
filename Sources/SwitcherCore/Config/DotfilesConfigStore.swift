import Foundation

/// Portable, dotfiles-friendly JSON snapshot of Switcher's configuration, per-app policies,
/// and learned personal dictionary (`~/.config/switcher/config.json`).
/// Never stores typed keystrokes or transient buffers.
public struct SwitcherDotfilesConfig: Codable, Equatable, Sendable {
    public struct SettingsSnapshot: Codable, Equatable, Sendable {
        public var cycleHotkey: CycleHotkeyPreset
        public var convertLastWordHotkey: ConvertLastWordHotkeyPreset
        public var undoAutoSwitchHotkey: UndoAutoSwitchHotkeyPreset
        public var customCycleShortcut: CustomShortcut?
        public var customConvertShortcut: CustomShortcut?
        public var customUndoShortcut: CustomShortcut?
        public var directLanguageHotkeys: DirectLanguageHotkeyPreset
        public var doubleTapIntervalMs: Double
        public var isAutoSwitchEnabled: Bool
        public var isRetroactiveAutoCorrectEnabled: Bool
        public var fixDoubleCapitals: Bool
        public var isQuickBackspaceUndoEnabled: Bool
        public var textInjectionMethod: TextInjectionMethod
        public var detectionSensitivity: DetectionSensitivity
        public var minimumWordLength: Int
        public var useOnDeviceAI: Bool
        public var enableTypoShield: Bool
        public var autoEnglishInLaunchersAndSearch: Bool
        public var rememberLayoutPerApp: Bool
        public var playSoundOnAutoCorrect: Bool
        public var showMicroHUD: Bool
        public var microHUDPosition: MicroHUDPosition
        public var showLanguageFlags: Bool
        public var showBufferDiagnostics: Bool
        public var cycleLanguages: [SupportedLanguage]
        public var autoSwitchLanguages: [SupportedLanguage]
        public var preferredSourceIDs: [String: String]

        public init(
            cycleHotkey: CycleHotkeyPreset,
            convertLastWordHotkey: ConvertLastWordHotkeyPreset,
            undoAutoSwitchHotkey: UndoAutoSwitchHotkeyPreset,
            customCycleShortcut: CustomShortcut? = nil,
            customConvertShortcut: CustomShortcut? = nil,
            customUndoShortcut: CustomShortcut? = nil,
            directLanguageHotkeys: DirectLanguageHotkeyPreset = .disabled,
            doubleTapIntervalMs: Double,
            isAutoSwitchEnabled: Bool,
            isRetroactiveAutoCorrectEnabled: Bool,
            fixDoubleCapitals: Bool = false,
            isQuickBackspaceUndoEnabled: Bool,
            textInjectionMethod: TextInjectionMethod,
            detectionSensitivity: DetectionSensitivity,
            minimumWordLength: Int,
            useOnDeviceAI: Bool,
            enableTypoShield: Bool,
            autoEnglishInLaunchersAndSearch: Bool,
            rememberLayoutPerApp: Bool,
            playSoundOnAutoCorrect: Bool,
            showMicroHUD: Bool = true,
            microHUDPosition: MicroHUDPosition = .topCenter,
            showLanguageFlags: Bool = true,
            showBufferDiagnostics: Bool,
            cycleLanguages: [SupportedLanguage],
            autoSwitchLanguages: [SupportedLanguage],
            preferredSourceIDs: [String: String]
        ) {
            self.cycleHotkey = cycleHotkey
            self.convertLastWordHotkey = convertLastWordHotkey
            self.undoAutoSwitchHotkey = undoAutoSwitchHotkey
            self.customCycleShortcut = customCycleShortcut
            self.customConvertShortcut = customConvertShortcut
            self.customUndoShortcut = customUndoShortcut
            self.directLanguageHotkeys = directLanguageHotkeys
            self.doubleTapIntervalMs = doubleTapIntervalMs
            self.isAutoSwitchEnabled = isAutoSwitchEnabled
            self.isRetroactiveAutoCorrectEnabled = isRetroactiveAutoCorrectEnabled
            self.fixDoubleCapitals = fixDoubleCapitals
            self.isQuickBackspaceUndoEnabled = isQuickBackspaceUndoEnabled
            self.textInjectionMethod = textInjectionMethod
            self.detectionSensitivity = detectionSensitivity
            self.minimumWordLength = minimumWordLength
            self.useOnDeviceAI = useOnDeviceAI
            self.enableTypoShield = enableTypoShield
            self.autoEnglishInLaunchersAndSearch = autoEnglishInLaunchersAndSearch
            self.rememberLayoutPerApp = rememberLayoutPerApp
            self.playSoundOnAutoCorrect = playSoundOnAutoCorrect
            self.showMicroHUD = showMicroHUD
            self.microHUDPosition = microHUDPosition
            self.showLanguageFlags = showLanguageFlags
            self.showBufferDiagnostics = showBufferDiagnostics
            self.cycleLanguages = cycleLanguages
            self.autoSwitchLanguages = autoSwitchLanguages
            self.preferredSourceIDs = preferredSourceIDs
        }

        private enum CodingKeys: String, CodingKey {
            case cycleHotkey, convertLastWordHotkey, undoAutoSwitchHotkey
            case customCycleShortcut, customConvertShortcut, customUndoShortcut, directLanguageHotkeys
            case doubleTapIntervalMs, isAutoSwitchEnabled, isRetroactiveAutoCorrectEnabled, fixDoubleCapitals
            case isQuickBackspaceUndoEnabled, textInjectionMethod, detectionSensitivity
            case minimumWordLength, useOnDeviceAI, enableTypoShield
            case autoEnglishInLaunchersAndSearch, rememberLayoutPerApp, playSoundOnAutoCorrect
            case showMicroHUD, microHUDPosition, showLanguageFlags, showBufferDiagnostics
            case cycleLanguages, autoSwitchLanguages, preferredSourceIDs
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cycleHotkey = try c.decode(CycleHotkeyPreset.self, forKey: .cycleHotkey)
            convertLastWordHotkey = try c.decode(ConvertLastWordHotkeyPreset.self, forKey: .convertLastWordHotkey)
            undoAutoSwitchHotkey = try c.decode(UndoAutoSwitchHotkeyPreset.self, forKey: .undoAutoSwitchHotkey)
            customCycleShortcut = try c.decodeIfPresent(CustomShortcut.self, forKey: .customCycleShortcut)
            customConvertShortcut = try c.decodeIfPresent(CustomShortcut.self, forKey: .customConvertShortcut)
            customUndoShortcut = try c.decodeIfPresent(CustomShortcut.self, forKey: .customUndoShortcut)
            directLanguageHotkeys = try c.decodeIfPresent(DirectLanguageHotkeyPreset.self, forKey: .directLanguageHotkeys) ?? .disabled
            doubleTapIntervalMs = try c.decode(Double.self, forKey: .doubleTapIntervalMs)
            isAutoSwitchEnabled = try c.decode(Bool.self, forKey: .isAutoSwitchEnabled)
            isRetroactiveAutoCorrectEnabled = try c.decode(Bool.self, forKey: .isRetroactiveAutoCorrectEnabled)
            fixDoubleCapitals = try c.decodeIfPresent(Bool.self, forKey: .fixDoubleCapitals) ?? false
            isQuickBackspaceUndoEnabled = try c.decode(Bool.self, forKey: .isQuickBackspaceUndoEnabled)
            textInjectionMethod = try c.decode(TextInjectionMethod.self, forKey: .textInjectionMethod)
            detectionSensitivity = try c.decode(DetectionSensitivity.self, forKey: .detectionSensitivity)
            minimumWordLength = try c.decode(Int.self, forKey: .minimumWordLength)
            useOnDeviceAI = try c.decode(Bool.self, forKey: .useOnDeviceAI)
            enableTypoShield = try c.decode(Bool.self, forKey: .enableTypoShield)
            autoEnglishInLaunchersAndSearch = try c.decodeIfPresent(Bool.self, forKey: .autoEnglishInLaunchersAndSearch) ?? true
            rememberLayoutPerApp = try c.decode(Bool.self, forKey: .rememberLayoutPerApp)
            playSoundOnAutoCorrect = try c.decode(Bool.self, forKey: .playSoundOnAutoCorrect)
            showMicroHUD = try c.decodeIfPresent(Bool.self, forKey: .showMicroHUD) ?? true
            microHUDPosition = try c.decodeIfPresent(MicroHUDPosition.self, forKey: .microHUDPosition) ?? .topCenter
            showLanguageFlags = try c.decodeIfPresent(Bool.self, forKey: .showLanguageFlags) ?? true
            showBufferDiagnostics = try c.decode(Bool.self, forKey: .showBufferDiagnostics)
            cycleLanguages = try c.decode([SupportedLanguage].self, forKey: .cycleLanguages)
            autoSwitchLanguages = try c.decode([SupportedLanguage].self, forKey: .autoSwitchLanguages)
            preferredSourceIDs = try c.decode([String: String].self, forKey: .preferredSourceIDs)
        }
    }

    public struct AdaptiveDictionarySnapshot: Codable, Equatable, Sendable {
        public var permanentIgnoredWords: [String]
        public var learnedSwitchRules: [String: SupportedLanguage]
        public var learnedProtectedSuffixes: [String]
        public var learnedProtectedPrefixes: [String]

        public init(
            permanentIgnoredWords: [String],
            learnedSwitchRules: [String: SupportedLanguage],
            learnedProtectedSuffixes: [String] = [],
            learnedProtectedPrefixes: [String] = []
        ) {
            self.permanentIgnoredWords = permanentIgnoredWords
            self.learnedSwitchRules = learnedSwitchRules
            self.learnedProtectedSuffixes = learnedProtectedSuffixes
            self.learnedProtectedPrefixes = learnedProtectedPrefixes
        }

        private enum CodingKeys: String, CodingKey {
            case permanentIgnoredWords
            case learnedSwitchRules
            case learnedProtectedSuffixes
            case learnedProtectedPrefixes
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            permanentIgnoredWords = try c.decodeIfPresent([String].self, forKey: .permanentIgnoredWords) ?? []
            learnedSwitchRules = try c.decodeIfPresent([String: SupportedLanguage].self, forKey: .learnedSwitchRules) ?? [:]
            learnedProtectedSuffixes = try c.decodeIfPresent([String].self, forKey: .learnedProtectedSuffixes) ?? []
            learnedProtectedPrefixes = try c.decodeIfPresent([String].self, forKey: .learnedProtectedPrefixes) ?? []
        }
    }

    public var schemaVersion: Int
    public var settings: SettingsSnapshot
    public var appPolicies: [ExcludedAppRule]
    public var adaptiveDictionary: AdaptiveDictionarySnapshot

    public init(
        schemaVersion: Int = 1,
        settings: SettingsSnapshot,
        appPolicies: [ExcludedAppRule],
        adaptiveDictionary: AdaptiveDictionarySnapshot
    ) {
        self.schemaVersion = schemaVersion
        self.settings = settings
        self.appPolicies = appPolicies
        self.adaptiveDictionary = adaptiveDictionary
    }

    /// Reject invalid input before mutating any live preferences.
    fileprivate func validate() throws {
        func invalid(_ message: String) -> NSError {
            NSError(domain: "com.switcher.app.config", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard schemaVersion == 1 else {
            throw invalid("Unsupported config schema version \(schemaVersion).")
        }
        guard !settings.cycleLanguages.isEmpty,
              Set(settings.cycleLanguages).count == settings.cycleLanguages.count,
              Set(settings.autoSwitchLanguages).count == settings.autoSwitchLanguages.count else {
            throw invalid("Choose at least one cycle language and remove duplicate languages.")
        }
        guard (2...5).contains(settings.minimumWordLength),
              (200...600).contains(settings.doubleTapIntervalMs) else {
            throw invalid("Use a minimum word length of 2–5 and a double-tap interval of 200–600 ms.")
        }
        let shortcuts = [settings.customCycleShortcut, settings.customConvertShortcut, settings.customUndoShortcut]
        guard shortcuts.compactMap({ $0 }).allSatisfy(\.isValidGlobalHotkey) else {
            throw invalid("Custom shortcuts must include Command, Control or Option, or use a function key.")
        }
    }
}

/// Manages reading and writing `~/.config/switcher/config.json` (respecting `XDG_CONFIG_HOME`)
/// for clean dotfiles version control and CLI config import/export.
public struct DotfilesConfigStore: Sendable {
    public let configURL: URL

    public static var applicationDefaults: UserDefaults {
        if Bundle.main.bundleIdentifier == "com.switcher.app" { return .standard }
        return UserDefaults(suiteName: "com.switcher.app") ?? .standard
    }

    public init(configURL: URL? = nil) {
        if let configURL {
            self.configURL = configURL
        } else {
            self.configURL = Self.defaultConfigURL()
        }
    }

    public static func defaultConfigURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if let xdg = environment["XDG_CONFIG_HOME"], !xdg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return URL(fileURLWithPath: xdg, isDirectory: true)
                .appendingPathComponent("switcher", isDirectory: true)
                .appendingPathComponent("config.json")
        }
        return homeDirectory
            .appendingPathComponent(".config", isDirectory: true)
            .appendingPathComponent("switcher", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: configURL.path)
    }

    public func write(_ config: SwitcherDotfilesConfig) throws {
        let dir = configURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var data = try encoder.encode(config)
        data.append(0x0A) // trailing newline for clean git diffs
        try data.write(to: configURL, options: .atomic)
    }

    public func read() throws -> SwitcherDotfilesConfig {
        let data = try Data(contentsOf: configURL)
        let config = try JSONDecoder().decode(SwitcherDotfilesConfig.self, from: data)
        try config.validate()
        return config
    }

    /// The CLI and the app may use different XDG_CONFIG_HOME directories. Hand off
    /// the actual snapshot privately and send only a revision through distributed notifications.
    private static let pendingKey = "switcher.pendingCLIImport"

    private struct PendingImport: Codable {
        let revision: String
        let config: SwitcherDotfilesConfig
    }

    public static func stageCLIImport(
        _ config: SwitcherDotfilesConfig,
        defaults: UserDefaults
    ) throws -> String {
        try config.validate()
        let pending = PendingImport(revision: UUID().uuidString, config: config)
        defaults.set(try JSONEncoder().encode(pending), forKey: pendingKey)
        // This process exits immediately after notifying another process.
        guard defaults.synchronize() else { throw CocoaError(.fileWriteUnknown) }
        return pending.revision
    }

    public static func pendingCLIImport(
        revision: String,
        defaults: UserDefaults = applicationDefaults
    ) throws -> SwitcherDotfilesConfig? {
        guard UUID(uuidString: revision) != nil,
              let data = defaults.data(forKey: pendingKey) else { return nil }
        let pending = try JSONDecoder().decode(PendingImport.self, from: data)
        guard pending.revision == revision else { return nil }
        defaults.removeObject(forKey: pendingKey)
        try pending.config.validate()
        return pending.config
    }

    /// Captures live state from `AppSettings`, `AppExclusionManager`, and `AdaptiveLearningStore`.
    @MainActor
    public static func capture(
        settings: AppSettings,
        exclusions: AppExclusionManager,
        adaptiveLearner: AdaptiveLearningStore
    ) -> SwitcherDotfilesConfig {
        let settingsSnap = SwitcherDotfilesConfig.SettingsSnapshot(
            cycleHotkey: settings.cycleHotkey,
            convertLastWordHotkey: settings.convertLastWordHotkey,
            undoAutoSwitchHotkey: settings.undoAutoSwitchHotkey,
            customCycleShortcut: settings.customCycleShortcut,
            customConvertShortcut: settings.customConvertShortcut,
            customUndoShortcut: settings.customUndoShortcut,
            directLanguageHotkeys: settings.directLanguageHotkeys,
            doubleTapIntervalMs: settings.doubleTapIntervalMs,
            isAutoSwitchEnabled: settings.isAutoSwitchEnabled,
            isRetroactiveAutoCorrectEnabled: settings.isRetroactiveAutoCorrectEnabled,
            fixDoubleCapitals: settings.fixDoubleCapitals,
            isQuickBackspaceUndoEnabled: settings.isQuickBackspaceUndoEnabled,
            textInjectionMethod: settings.textInjectionMethod,
            detectionSensitivity: settings.detectionSensitivity,
            minimumWordLength: settings.minimumWordLength,
            useOnDeviceAI: settings.useOnDeviceAI,
            enableTypoShield: settings.enableTypoShield,
            autoEnglishInLaunchersAndSearch: settings.autoEnglishInLaunchersAndSearch,
            rememberLayoutPerApp: settings.rememberLayoutPerApp,
            playSoundOnAutoCorrect: settings.playSoundOnAutoCorrect,
            showMicroHUD: settings.showMicroHUD,
            microHUDPosition: settings.microHUDPosition,
            showLanguageFlags: settings.showLanguageFlags,
            showBufferDiagnostics: settings.showBufferDiagnostics,
            cycleLanguages: settings.cycleLanguages,
            autoSwitchLanguages: settings.autoSwitchLanguages,
            preferredSourceIDs: settings.preferredSourceIDs
        )
        let adaptiveSnap = SwitcherDotfilesConfig.AdaptiveDictionarySnapshot(
            permanentIgnoredWords: adaptiveLearner.permanentIgnoredWords.sorted(),
            learnedSwitchRules: adaptiveLearner.learnedSwitchRules,
            learnedProtectedSuffixes: adaptiveLearner.learnedProtectedSuffixes.sorted(),
            learnedProtectedPrefixes: adaptiveLearner.learnedProtectedPrefixes.sorted()
        )
        return SwitcherDotfilesConfig(
            schemaVersion: 1,
            settings: settingsSnap,
            appPolicies: exclusions.rules,
            adaptiveDictionary: adaptiveSnap
        )
    }

    /// Applies a loaded dotfiles config onto live `AppSettings`, `AppExclusionManager`, and `AdaptiveLearningStore`.
    @MainActor
    public static func apply(
        _ config: SwitcherDotfilesConfig,
        to settings: AppSettings,
        exclusions: AppExclusionManager,
        adaptiveLearner: AdaptiveLearningStore
    ) {
        let s = config.settings
        settings.cycleHotkey = s.cycleHotkey
        settings.convertLastWordHotkey = s.convertLastWordHotkey
        settings.undoAutoSwitchHotkey = s.undoAutoSwitchHotkey
        settings.customCycleShortcut = s.customCycleShortcut
        settings.customConvertShortcut = s.customConvertShortcut
        settings.customUndoShortcut = s.customUndoShortcut
        settings.directLanguageHotkeys = s.directLanguageHotkeys
        settings.doubleTapIntervalMs = s.doubleTapIntervalMs
        settings.isAutoSwitchEnabled = s.isAutoSwitchEnabled
        settings.isRetroactiveAutoCorrectEnabled = s.isRetroactiveAutoCorrectEnabled
        settings.fixDoubleCapitals = s.fixDoubleCapitals
        settings.isQuickBackspaceUndoEnabled = s.isQuickBackspaceUndoEnabled
        settings.textInjectionMethod = s.textInjectionMethod
        settings.detectionSensitivity = s.detectionSensitivity
        settings.minimumWordLength = s.minimumWordLength
        settings.useOnDeviceAI = s.useOnDeviceAI
        settings.enableTypoShield = s.enableTypoShield
        settings.autoEnglishInLaunchersAndSearch = s.autoEnglishInLaunchersAndSearch
        settings.rememberLayoutPerApp = s.rememberLayoutPerApp
        settings.playSoundOnAutoCorrect = s.playSoundOnAutoCorrect
        settings.showMicroHUD = s.showMicroHUD
        settings.microHUDPosition = s.microHUDPosition
        settings.showLanguageFlags = s.showLanguageFlags
        settings.showBufferDiagnostics = s.showBufferDiagnostics
        if !s.cycleLanguages.isEmpty {
            settings.cycleLanguages = s.cycleLanguages
        }
        settings.autoSwitchLanguages = s.autoSwitchLanguages
        settings.preferredSourceIDs = s.preferredSourceIDs

        exclusions.replaceAllRules(config.appPolicies)
        adaptiveLearner.replaceAllLearnedData(
            permanentIgnoredWords: Set(config.adaptiveDictionary.permanentIgnoredWords),
            learnedSwitchRules: config.adaptiveDictionary.learnedSwitchRules,
            learnedProtectedSuffixes: Set(config.adaptiveDictionary.learnedProtectedSuffixes),
            learnedProtectedPrefixes: Set(config.adaptiveDictionary.learnedProtectedPrefixes)
        )
    }
}
