import Foundation

/// Portable, dotfiles-friendly JSON snapshot of Switcher's configuration, per-app policies,
/// and learned personal dictionary (`~/.config/switcher/config.json`).
/// Never stores typed keystrokes or transient buffers.
public struct SwitcherDotfilesConfig: Codable, Equatable, Sendable {
    public struct SettingsSnapshot: Codable, Equatable, Sendable {
        public var cycleHotkey: CycleHotkeyPreset
        public var convertLastWordHotkey: ConvertLastWordHotkeyPreset
        public var undoAutoSwitchHotkey: UndoAutoSwitchHotkeyPreset
        public var doubleTapIntervalMs: Double
        public var isAutoSwitchEnabled: Bool
        public var isRetroactiveAutoCorrectEnabled: Bool
        public var isQuickBackspaceUndoEnabled: Bool
        public var textInjectionMethod: TextInjectionMethod
        public var detectionSensitivity: DetectionSensitivity
        public var minimumWordLength: Int
        public var useOnDeviceAI: Bool
        public var enableTypoShield: Bool
        public var autoEnglishInLaunchersAndSearch: Bool
        public var rememberLayoutPerApp: Bool
        public var playSoundOnAutoCorrect: Bool
        public var showBufferDiagnostics: Bool
        public var cycleLanguages: [SupportedLanguage]
        public var autoSwitchLanguages: [SupportedLanguage]
        public var preferredSourceIDs: [String: String]

        public init(
            cycleHotkey: CycleHotkeyPreset,
            convertLastWordHotkey: ConvertLastWordHotkeyPreset,
            undoAutoSwitchHotkey: UndoAutoSwitchHotkeyPreset,
            doubleTapIntervalMs: Double,
            isAutoSwitchEnabled: Bool,
            isRetroactiveAutoCorrectEnabled: Bool,
            isQuickBackspaceUndoEnabled: Bool,
            textInjectionMethod: TextInjectionMethod,
            detectionSensitivity: DetectionSensitivity,
            minimumWordLength: Int,
            useOnDeviceAI: Bool,
            enableTypoShield: Bool,
            autoEnglishInLaunchersAndSearch: Bool,
            rememberLayoutPerApp: Bool,
            playSoundOnAutoCorrect: Bool,
            showBufferDiagnostics: Bool,
            cycleLanguages: [SupportedLanguage],
            autoSwitchLanguages: [SupportedLanguage],
            preferredSourceIDs: [String: String]
        ) {
            self.cycleHotkey = cycleHotkey
            self.convertLastWordHotkey = convertLastWordHotkey
            self.undoAutoSwitchHotkey = undoAutoSwitchHotkey
            self.doubleTapIntervalMs = doubleTapIntervalMs
            self.isAutoSwitchEnabled = isAutoSwitchEnabled
            self.isRetroactiveAutoCorrectEnabled = isRetroactiveAutoCorrectEnabled
            self.isQuickBackspaceUndoEnabled = isQuickBackspaceUndoEnabled
            self.textInjectionMethod = textInjectionMethod
            self.detectionSensitivity = detectionSensitivity
            self.minimumWordLength = minimumWordLength
            self.useOnDeviceAI = useOnDeviceAI
            self.enableTypoShield = enableTypoShield
            self.autoEnglishInLaunchersAndSearch = autoEnglishInLaunchersAndSearch
            self.rememberLayoutPerApp = rememberLayoutPerApp
            self.playSoundOnAutoCorrect = playSoundOnAutoCorrect
            self.showBufferDiagnostics = showBufferDiagnostics
            self.cycleLanguages = cycleLanguages
            self.autoSwitchLanguages = autoSwitchLanguages
            self.preferredSourceIDs = preferredSourceIDs
        }
    }

    public struct AdaptiveDictionarySnapshot: Codable, Equatable, Sendable {
        public var permanentIgnoredWords: [String]
        public var learnedSwitchRules: [String: SupportedLanguage]

        public init(
            permanentIgnoredWords: [String],
            learnedSwitchRules: [String: SupportedLanguage]
        ) {
            self.permanentIgnoredWords = permanentIgnoredWords
            self.learnedSwitchRules = learnedSwitchRules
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
}

/// Manages reading and writing `~/.config/switcher/config.json` (respecting `XDG_CONFIG_HOME`)
/// for clean dotfiles version control and CLI config import/export.
public struct DotfilesConfigStore: Sendable {
    public let configURL: URL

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
        let decoder = JSONDecoder()
        return try decoder.decode(SwitcherDotfilesConfig.self, from: data)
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
            doubleTapIntervalMs: settings.doubleTapIntervalMs,
            isAutoSwitchEnabled: settings.isAutoSwitchEnabled,
            isRetroactiveAutoCorrectEnabled: settings.isRetroactiveAutoCorrectEnabled,
            isQuickBackspaceUndoEnabled: settings.isQuickBackspaceUndoEnabled,
            textInjectionMethod: settings.textInjectionMethod,
            detectionSensitivity: settings.detectionSensitivity,
            minimumWordLength: settings.minimumWordLength,
            useOnDeviceAI: settings.useOnDeviceAI,
            enableTypoShield: settings.enableTypoShield,
            autoEnglishInLaunchersAndSearch: settings.autoEnglishInLaunchersAndSearch,
            rememberLayoutPerApp: settings.rememberLayoutPerApp,
            playSoundOnAutoCorrect: settings.playSoundOnAutoCorrect,
            showBufferDiagnostics: settings.showBufferDiagnostics,
            cycleLanguages: settings.cycleLanguages,
            autoSwitchLanguages: settings.autoSwitchLanguages,
            preferredSourceIDs: settings.preferredSourceIDs
        )
        let adaptiveSnap = SwitcherDotfilesConfig.AdaptiveDictionarySnapshot(
            permanentIgnoredWords: adaptiveLearner.permanentIgnoredWords.sorted(),
            learnedSwitchRules: adaptiveLearner.learnedSwitchRules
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
        settings.doubleTapIntervalMs = s.doubleTapIntervalMs
        settings.isAutoSwitchEnabled = s.isAutoSwitchEnabled
        settings.isRetroactiveAutoCorrectEnabled = s.isRetroactiveAutoCorrectEnabled
        settings.isQuickBackspaceUndoEnabled = s.isQuickBackspaceUndoEnabled
        settings.textInjectionMethod = s.textInjectionMethod
        settings.detectionSensitivity = s.detectionSensitivity
        settings.minimumWordLength = s.minimumWordLength
        settings.useOnDeviceAI = s.useOnDeviceAI
        settings.enableTypoShield = s.enableTypoShield
        settings.autoEnglishInLaunchersAndSearch = s.autoEnglishInLaunchersAndSearch
        settings.rememberLayoutPerApp = s.rememberLayoutPerApp
        settings.playSoundOnAutoCorrect = s.playSoundOnAutoCorrect
        settings.showBufferDiagnostics = s.showBufferDiagnostics
        if !s.cycleLanguages.isEmpty {
            settings.cycleLanguages = s.cycleLanguages
        }
        settings.autoSwitchLanguages = s.autoSwitchLanguages
        settings.preferredSourceIDs = s.preferredSourceIDs

        exclusions.replaceAllRules(config.appPolicies)
        adaptiveLearner.replaceAllLearnedData(
            permanentIgnoredWords: Set(config.adaptiveDictionary.permanentIgnoredWords),
            learnedSwitchRules: config.adaptiveDictionary.learnedSwitchRules
        )
    }
}
