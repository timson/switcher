import Foundation

/// User preferences persisted in `UserDefaults`.
@MainActor
public final class AppSettings: ObservableObject {
    private enum Keys {
        static let cycleHotkey = "switcher.cycleHotkey"
        static let convertLastWordHotkey = "switcher.convertLastWordHotkey"
        static let undoAutoSwitchHotkey = "switcher.undoAutoSwitchHotkey"
        static let customCycleShortcut = "switcher.customCycleShortcut"
        static let customConvertShortcut = "switcher.customConvertShortcut"
        static let customUndoShortcut = "switcher.customUndoShortcut"
        static let directLanguageHotkeys = "switcher.directLanguageHotkeys"
        static let doubleTapIntervalMs = "switcher.doubleTapIntervalMs"
        static let isPaused = "switcher.isPaused"
        static let isAutoSwitchEnabled = "switcher.isAutoSwitchEnabled"
        static let isRetroactiveAutoCorrectEnabled = "switcher.isRetroactiveAutoCorrectEnabled"
        static let fixDoubleCapitals = "switcher.fixDoubleCapitals"
        static let isQuickBackspaceUndoEnabled = "switcher.isQuickBackspaceUndoEnabled"
        static let textInjectionMethod = "switcher.textInjectionMethod"
        static let detectionSensitivity = "switcher.detectionSensitivity"
        static let minimumWordLength = "switcher.minimumWordLength"
        static let useOnDeviceAI = "switcher.useOnDeviceAI"
        static let enableTypoShield = "switcher.enableTypoShield"
        static let autoEnglishInLaunchersAndSearch = "switcher.autoEnglishInLaunchersAndSearch"
        static let syncDotfilesConfig = "switcher.syncDotfilesConfig"
        static let rememberLayoutPerApp = "switcher.rememberLayoutPerApp"
        static let playSoundOnAutoCorrect = "switcher.playSoundOnAutoCorrect"
        static let showMicroHUD = "switcher.showMicroHUD"
        static let microHUDPosition = "switcher.microHUDPosition"
        static let showLanguageFlags = "switcher.showLanguageFlags"
        static let enabledLanguages = "switcher.enabledLanguages"
        static let autoSwitchLanguages = "switcher.autoSwitchLanguages"
        static let preferredSourceIDs = "switcher.preferredSourceIDs"
        static let showBufferDiagnostics = "switcher.showBufferDiagnostics"
    }

    private let defaults: UserDefaults

    @Published public var cycleHotkey: CycleHotkeyPreset {
        didSet { defaults.set(cycleHotkey.rawValue, forKey: Keys.cycleHotkey) }
    }

    /// Global hotkey to retroactively convert the last typed word (Phase 3).
    @Published public var convertLastWordHotkey: ConvertLastWordHotkeyPreset {
        didSet { defaults.set(convertLastWordHotkey.rawValue, forKey: Keys.convertLastWordHotkey) }
    }

    /// Global hotkey to undo the last automatic correction (Phase 3).
    @Published public var undoAutoSwitchHotkey: UndoAutoSwitchHotkeyPreset {
        didSet { defaults.set(undoAutoSwitchHotkey.rawValue, forKey: Keys.undoAutoSwitchHotkey) }
    }

    /// Optional custom recorded shortcut overriding `cycleHotkey`.
    @Published public var customCycleShortcut: CustomShortcut? {
        didSet { Self.storeCodable(customCycleShortcut, forKey: Keys.customCycleShortcut, in: defaults) }
    }

    /// Optional custom recorded shortcut overriding `convertLastWordHotkey`.
    @Published public var customConvertShortcut: CustomShortcut? {
        didSet { Self.storeCodable(customConvertShortcut, forKey: Keys.customConvertShortcut, in: defaults) }
    }

    /// Optional custom recorded shortcut overriding `undoAutoSwitchHotkey`.
    @Published public var customUndoShortcut: CustomShortcut? {
        didSet { Self.storeCodable(customUndoShortcut, forKey: Keys.customUndoShortcut, in: defaults) }
    }

    public var effectiveCycleHotkeyLabel: String {
        customCycleShortcut?.displayLabel ?? cycleHotkey.shortLabel
    }

    public var effectiveConvertHotkeyLabel: String {
        customConvertShortcut?.displayLabel ?? convertLastWordHotkey.shortLabel
    }

    public var effectiveUndoHotkeyLabel: String {
        customUndoShortcut?.displayLabel ?? undoAutoSwitchHotkey.shortLabel
    }

    /// Optional direct left/right modifier keys (e.g. Left ⌘ = EN, Right ⌘ = Secondary).
    @Published public var directLanguageHotkeys: DirectLanguageHotkeyPreset {
        didSet { defaults.set(directLanguageHotkeys.rawValue, forKey: Keys.directLanguageHotkeys) }
    }

    /// Maximum interval in milliseconds between two Shift releases for double-tap Shift.
    @Published public var doubleTapIntervalMs: Double {
        didSet { defaults.set(doubleTapIntervalMs, forKey: Keys.doubleTapIntervalMs) }
    }

    /// Quick pause toggle (pauses background buffering and auto-switching).
    @Published public var isPaused: Bool {
        didSet { defaults.set(isPaused, forKey: Keys.isPaused) }
    }

    /// Enables Phase 2 automatic layout switching on word boundaries.
    @Published public var isAutoSwitchEnabled: Bool {
        didSet { defaults.set(isAutoSwitchEnabled, forKey: Keys.isAutoSwitchEnabled) }
    }

    /// Enables Phase 3 retroactive deletion & re-typing of the mistyped word when auto-switch fires.
    @Published public var isRetroactiveAutoCorrectEnabled: Bool {
        didSet { defaults.set(isRetroactiveAutoCorrectEnabled, forKey: Keys.isRetroactiveAutoCorrectEnabled) }
    }

    /// Fixes accidental double capitals (`ПРивет` -> `Привет`, `HEllo` -> `Hello`) on word boundary.
    @Published public var fixDoubleCapitals: Bool {
        didSet { defaults.set(fixDoubleCapitals, forKey: Keys.fixDoubleCapitals) }
    }

    /// Allows pressing plain Backspace immediately after an auto-correction to revert it and ignore that word.
    @Published public var isQuickBackspaceUndoEnabled: Bool {
        didSet { defaults.set(isQuickBackspaceUndoEnabled, forKey: Keys.isQuickBackspaceUndoEnabled) }
    }

    /// Strategy for injecting converted text into target apps.
    @Published public var textInjectionMethod: TextInjectionMethod {
        didSet { defaults.set(textInjectionMethod.rawValue, forKey: Keys.textInjectionMethod) }
    }

    /// Controls confidence margin and n-gram thresholds for Phase 2 detection.
    @Published public var detectionSensitivity: DetectionSensitivity {
        didSet { defaults.set(detectionSensitivity.rawValue, forKey: Keys.detectionSensitivity) }
    }

    /// Minimum word length eligible for auto-switching (2...5).
    @Published public var minimumWordLength: Int {
        didSet {
            let clamped = min(5, max(2, minimumWordLength))
            if clamped != minimumWordLength {
                minimumWordLength = clamped
            }
            defaults.set(clamped, forKey: Keys.minimumWordLength)
        }
    }

    /// Enables macOS 100K+ system dictionaries (`NSSpellChecker`), `NLEmbedding`, and `NLLanguageRecognizer`.
    @Published public var useOnDeviceAI: Bool {
        didSet { defaults.set(useOnDeviceAI, forKey: Keys.useOnDeviceAI) }
    }

    /// Protects against false-alarm switching on 1-letter typos in the active language.
    @Published public var enableTypoShield: Bool {
        didSet { defaults.set(enableTypoShield, forKey: Keys.enableTypoShield) }
    }

    /// Automatically switches to English and suspends auto-switching inside Spotlight, Raycast, Alfred,
    /// and Search / Browser URL bars (`AXSearchField`).
    @Published public var autoEnglishInLaunchersAndSearch: Bool {
        didSet { defaults.set(autoEnglishInLaunchersAndSearch, forKey: Keys.autoEnglishInLaunchersAndSearch) }
    }

    /// Automatically syncs settings, app policies, and learned dictionary to `~/.config/switcher/config.json`.
    @Published public var syncDotfilesConfig: Bool {
        didSet { defaults.set(syncDotfilesConfig, forKey: Keys.syncDotfilesConfig) }
    }

    /// Automatically remembers and restores the last keyboard layout used in each macOS application.
    @Published public var rememberLayoutPerApp: Bool {
        didSet { defaults.set(rememberLayoutPerApp, forKey: Keys.rememberLayoutPerApp) }
    }

    /// Plays a subtle system sound cue when retroactive auto-correction triggers.
    @Published public var playSoundOnAutoCorrect: Bool {
        didSet { defaults.set(playSoundOnAutoCorrect, forKey: Keys.playSoundOnAutoCorrect) }
    }

    /// Shows a brief, non-focus-stealing floating Micro-HUD pill (`EN → RU`) on layout switch.
    @Published public var showMicroHUD: Bool {
        didSet { defaults.set(showMicroHUD, forKey: Keys.showMicroHUD) }
    }

    /// Position for the floating Micro-HUD pill.
    @Published public var microHUDPosition: MicroHUDPosition {
        didSet { defaults.set(microHUDPosition.rawValue, forKey: Keys.microHUDPosition) }
    }

    /// Shows optional country flags next to language badges in the menu bar, HUD, and Preferences.
    @Published public var showLanguageFlags: Bool {
        didSet { defaults.set(showLanguageFlags, forKey: Keys.showLanguageFlags) }
    }

    /// Ordered list of languages included in manual hotkey cycling (`⌥ Space` / `⌘ ⇧ Z`).
    @Published public var cycleLanguages: [SupportedLanguage] {
        didSet {
            defaults.set(cycleLanguages.map(\.rawValue), forKey: Keys.enabledLanguages)
        }
    }

    /// Ordered list of languages eligible for **automatic** layout switching.
    /// Defaults to English + Russian only (Hebrew and extra layouts remain in manual cycling unless enabled).
    @Published public var autoSwitchLanguages: [SupportedLanguage] {
        didSet {
            defaults.set(autoSwitchLanguages.map(\.rawValue), forKey: Keys.autoSwitchLanguages)
        }
    }

    /// Optional preferred macOS Input Source ID per language (e.g., Russian vs Russian Phonetic).
    @Published public var preferredSourceIDs: [String: String] {
        didSet { defaults.set(preferredSourceIDs, forKey: Keys.preferredSourceIDs) }
    }

    /// Shows the live buffer & detection inspector inside the menu bar popover.
    @Published public var showBufferDiagnostics: Bool {
        didSet { defaults.set(showBufferDiagnostics, forKey: Keys.showBufferDiagnostics) }
    }

    public var detectionConfig: DetectionConfig {
        DetectionConfig(
            minimumWordLength: minimumWordLength,
            sensitivity: detectionSensitivity,
            useOnDeviceAI: useOnDeviceAI,
            enableTypoShield: enableTypoShield
        )
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawHotkey = defaults.string(forKey: Keys.cycleHotkey),
           let parsed = CycleHotkeyPreset(rawValue: rawHotkey) {
            self.cycleHotkey = parsed
        } else {
            self.cycleHotkey = .optionSpace
        }

        if let rawConvert = defaults.string(forKey: Keys.convertLastWordHotkey),
           let parsed = ConvertLastWordHotkeyPreset(rawValue: rawConvert) {
            self.convertLastWordHotkey = parsed
        } else {
            self.convertLastWordHotkey = .commandShiftZ
        }

        if let rawUndo = defaults.string(forKey: Keys.undoAutoSwitchHotkey),
           let parsed = UndoAutoSwitchHotkeyPreset(rawValue: rawUndo) {
            self.undoAutoSwitchHotkey = parsed
        } else {
            self.undoAutoSwitchHotkey = .controlOptionZ
        }

        self.customCycleShortcut = Self.loadCodable(CustomShortcut.self, forKey: Keys.customCycleShortcut, from: defaults)
        self.customConvertShortcut = Self.loadCodable(CustomShortcut.self, forKey: Keys.customConvertShortcut, from: defaults)
        self.customUndoShortcut = Self.loadCodable(CustomShortcut.self, forKey: Keys.customUndoShortcut, from: defaults)

        if let rawDirect = defaults.string(forKey: Keys.directLanguageHotkeys),
           let parsedDirect = DirectLanguageHotkeyPreset(rawValue: rawDirect) {
            self.directLanguageHotkeys = parsedDirect
        } else {
            self.directLanguageHotkeys = .disabled
        }

        let storedInterval = defaults.double(forKey: Keys.doubleTapIntervalMs)
        self.doubleTapIntervalMs = storedInterval > 0 ? storedInterval : 350

        self.isPaused = defaults.bool(forKey: Keys.isPaused)

        if defaults.object(forKey: Keys.isAutoSwitchEnabled) != nil {
            self.isAutoSwitchEnabled = defaults.bool(forKey: Keys.isAutoSwitchEnabled)
        } else {
            self.isAutoSwitchEnabled = true
        }

        if defaults.object(forKey: Keys.isRetroactiveAutoCorrectEnabled) != nil {
            self.isRetroactiveAutoCorrectEnabled = defaults.bool(forKey: Keys.isRetroactiveAutoCorrectEnabled)
        } else {
            self.isRetroactiveAutoCorrectEnabled = true
        }

        self.fixDoubleCapitals = defaults.bool(forKey: Keys.fixDoubleCapitals)

        if defaults.object(forKey: Keys.isQuickBackspaceUndoEnabled) != nil {
            self.isQuickBackspaceUndoEnabled = defaults.bool(forKey: Keys.isQuickBackspaceUndoEnabled)
        } else {
            self.isQuickBackspaceUndoEnabled = true
        }

        if let rawMethod = defaults.string(forKey: Keys.textInjectionMethod),
           let parsed = TextInjectionMethod(rawValue: rawMethod) {
            self.textInjectionMethod = parsed
        } else {
            self.textInjectionMethod = .unicodeEvents
        }

        if let rawSens = defaults.string(forKey: Keys.detectionSensitivity),
           let parsedSens = DetectionSensitivity(rawValue: rawSens) {
            self.detectionSensitivity = parsedSens
        } else {
            self.detectionSensitivity = .balanced
        }

        let storedMinLen = defaults.integer(forKey: Keys.minimumWordLength)
        self.minimumWordLength = storedMinLen >= 2 && storedMinLen <= 5 ? storedMinLen : 3

        if defaults.object(forKey: Keys.useOnDeviceAI) != nil {
            self.useOnDeviceAI = defaults.bool(forKey: Keys.useOnDeviceAI)
        } else {
            self.useOnDeviceAI = true
        }

        if defaults.object(forKey: Keys.enableTypoShield) != nil {
            self.enableTypoShield = defaults.bool(forKey: Keys.enableTypoShield)
        } else {
            self.enableTypoShield = true
        }

        if defaults.object(forKey: Keys.autoEnglishInLaunchersAndSearch) != nil {
            self.autoEnglishInLaunchersAndSearch = defaults.bool(forKey: Keys.autoEnglishInLaunchersAndSearch)
        } else {
            self.autoEnglishInLaunchersAndSearch = true
        }

        self.syncDotfilesConfig = defaults.bool(forKey: Keys.syncDotfilesConfig)

        self.rememberLayoutPerApp = defaults.bool(forKey: Keys.rememberLayoutPerApp)
        self.playSoundOnAutoCorrect = defaults.bool(forKey: Keys.playSoundOnAutoCorrect)

        if defaults.object(forKey: Keys.showMicroHUD) != nil {
            self.showMicroHUD = defaults.bool(forKey: Keys.showMicroHUD)
        } else {
            self.showMicroHUD = true
        }

        if let rawPos = defaults.string(forKey: Keys.microHUDPosition),
           let parsedPos = MicroHUDPosition(rawValue: rawPos) {
            self.microHUDPosition = parsedPos
        } else {
            self.microHUDPosition = .topCenter
        }

        if defaults.object(forKey: Keys.showLanguageFlags) != nil {
            self.showLanguageFlags = defaults.bool(forKey: Keys.showLanguageFlags)
        } else {
            self.showLanguageFlags = true
        }

        if let storedLangs = defaults.stringArray(forKey: Keys.enabledLanguages) {
            let parsed = storedLangs.compactMap(SupportedLanguage.init(rawValue:))
            self.cycleLanguages = parsed.isEmpty ? SupportedLanguage.coreLanguages : parsed
        } else {
            self.cycleLanguages = SupportedLanguage.coreLanguages
        }

        if let storedAuto = defaults.stringArray(forKey: Keys.autoSwitchLanguages) {
            let parsed = storedAuto.compactMap(SupportedLanguage.init(rawValue:))
            // [] means the user unchecked every Auto language. Only fall back
            // for a nonempty list that contains no recognizable language.
            self.autoSwitchLanguages = !storedAuto.isEmpty && parsed.isEmpty
                ? SupportedLanguage.defaultAutoSwitchLanguages : parsed
        } else {
            self.autoSwitchLanguages = SupportedLanguage.defaultAutoSwitchLanguages
        }

        if let storedMap = defaults.dictionary(forKey: Keys.preferredSourceIDs) as? [String: String] {
            self.preferredSourceIDs = storedMap
        } else {
            self.preferredSourceIDs = [:]
        }

        if defaults.object(forKey: Keys.showBufferDiagnostics) != nil {
            self.showBufferDiagnostics = defaults.bool(forKey: Keys.showBufferDiagnostics)
        } else {
            self.showBufferDiagnostics = false
        }
    }

    public func preferredSourceID(for language: SupportedLanguage) -> String? {
        preferredSourceIDs[language.rawValue]
    }

    public func setPreferredSourceID(_ sourceID: String?, for language: SupportedLanguage) {
        var updated = preferredSourceIDs
        if let sourceID {
            updated[language.rawValue] = sourceID
        } else {
            updated.removeValue(forKey: language.rawValue)
        }
        preferredSourceIDs = updated
    }

    public func isLanguageEnabled(_ language: SupportedLanguage) -> Bool {
        cycleLanguages.contains(language)
    }

    public func setLanguage(_ language: SupportedLanguage, enabled: Bool) {
        if enabled {
            if !cycleLanguages.contains(language) {
                var next = Set(cycleLanguages)
                next.insert(language)
                cycleLanguages = SupportedLanguage.allCases.filter { next.contains($0) }
            }
        } else if cycleLanguages.count > 1 {
            cycleLanguages.removeAll { $0 == language }
            // Keep auto-switch languages a clean subset of enabled languages when possible.
            if autoSwitchLanguages.count > 1 {
                autoSwitchLanguages.removeAll { $0 == language }
            }
        }
    }

    public func isAutoSwitchLanguageEnabled(_ language: SupportedLanguage) -> Bool {
        autoSwitchLanguages.contains(language)
    }

    public func setAutoSwitchLanguage(_ language: SupportedLanguage, enabled: Bool) {
        if enabled {
            if !cycleLanguages.contains(language) {
                setLanguage(language, enabled: true)
            }
            if !autoSwitchLanguages.contains(language) {
                var next = Set(autoSwitchLanguages)
                next.insert(language)
                autoSwitchLanguages = SupportedLanguage.allCases.filter { next.contains($0) }
            }
        } else {
            autoSwitchLanguages.removeAll { $0 == language }
        }
    }

    private static func storeCodable<T: Encodable>(_ value: T?, forKey key: String, in defaults: UserDefaults) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private static func loadCodable<T: Decodable>(_ type: T.Type, forKey key: String, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
