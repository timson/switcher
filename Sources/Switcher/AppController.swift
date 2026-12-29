import Foundation
import AppKit
import Combine
import OSLog
import ServiceManagement
import SwitcherCore

/// Tabs in the native macOS Preferences window.
enum PreferencesTab: String, CaseIterable, Identifiable {
    case general
    case languages
    case shortcuts
    case apps
    case dictionaryAndCLI

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .languages: return "Languages"
        case .shortcuts: return "Shortcuts"
        case .apps: return "Apps"
        case .dictionaryAndCLI: return "Dictionary & CLI"
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "gearshape"
        case .languages: return "globe"
        case .shortcuts: return "command"
        case .apps: return "square.grid.2x2"
        case .dictionaryAndCLI: return "text.book.closed"
        }
    }
}

/// Isolated observable state for the Live Detection Inspector inside the menu bar popover.
/// While the popover is closed (`isLivePublishingEnabled == false`), updates only touch plain
/// stored properties so typing emits ZERO SwiftUI `objectWillChange` invalidations.
@MainActor
final class DiagnosticsStore: ObservableObject {
    @Published private(set) var currentWordBuffer: String = ""
    @Published private(set) var currentKeyCodes: [UInt16] = []
    @Published private(set) var recentCommittedWords: [CommittedWord] = []
    @Published private(set) var lastDetectionDecision: DetectionDecision?
    @Published private(set) var lastAutoSwitchSummary: String?
    @Published private(set) var autoSwitchCount: Int = 0

    @Published private(set) var decisionTimeMs: Double?
    @Published private(set) var editTimeMs: Double?
    private var storedDecisionTimeMs: Double?
    private var storedEditTimeMs: Double?
    private var isLivePublishingEnabled = false
    var collectsHistory = false {
        didSet { if !collectsHistory { clearAll() } }
    }
    private var storedRecentCommittedWords: [CommittedWord] = []
    private var storedLastDetectionDecision: DetectionDecision?
    private var storedLastAutoSwitchSummary: String?
    private var storedAutoSwitchCount: Int = 0

    func setLivePublishingEnabled(
        _ enabled: Bool,
        bufferSnapshot: (word: String, keyCodes: [UInt16])? = nil
    ) {
        isLivePublishingEnabled = enabled && collectsHistory
        guard isLivePublishingEnabled else { return }
        decisionTimeMs = storedDecisionTimeMs
        editTimeMs = storedEditTimeMs

        if let snapshot = bufferSnapshot {
            if currentWordBuffer != snapshot.word {
                currentWordBuffer = snapshot.word
            }
            if currentKeyCodes != snapshot.keyCodes {
                currentKeyCodes = snapshot.keyCodes
            }
        }
        if recentCommittedWords != storedRecentCommittedWords {
            recentCommittedWords = storedRecentCommittedWords
        }
        if lastDetectionDecision != storedLastDetectionDecision {
            lastDetectionDecision = storedLastDetectionDecision
        }
        if lastAutoSwitchSummary != storedLastAutoSwitchSummary {
            lastAutoSwitchSummary = storedLastAutoSwitchSummary
        }
        if autoSwitchCount != storedAutoSwitchCount {
            autoSwitchCount = storedAutoSwitchCount
        }
    }

    func updateBuffer(word: String, keyCodes: [UInt16]) {
        guard isLivePublishingEnabled else { return }
        if currentWordBuffer != word {
            currentWordBuffer = word
        }
        if currentKeyCodes != keyCodes {
            currentKeyCodes = keyCodes
        }
    }

    func clearBuffer() {
        guard isLivePublishingEnabled else { return }
        if !currentWordBuffer.isEmpty {
            currentWordBuffer = ""
        }
        if !currentKeyCodes.isEmpty {
            currentKeyCodes = []
        }
    }

    func recordCommittedWord(_ word: CommittedWord) {
        guard collectsHistory else { return }
        storedRecentCommittedWords.insert(word, at: 0)
        if storedRecentCommittedWords.count > 8 {
            storedRecentCommittedWords.removeLast(storedRecentCommittedWords.count - 8)
        }
        if isLivePublishingEnabled {
            recentCommittedWords = storedRecentCommittedWords
        }
    }

    func recordEditTime(_ milliseconds: Double) {
        guard collectsHistory else { return }
        storedEditTimeMs = milliseconds
        if isLivePublishingEnabled { editTimeMs = milliseconds }
    }

    func recordDetectionDecision(_ decision: DetectionDecision, elapsedMs: Double) {
        guard collectsHistory else { return }
        storedDecisionTimeMs = elapsedMs
        storedEditTimeMs = nil
        if isLivePublishingEnabled {
            decisionTimeMs = elapsedMs
            editTimeMs = nil
        }
        storedLastDetectionDecision = decision
        if isLivePublishingEnabled && lastDetectionDecision != decision {
            lastDetectionDecision = decision
        }
    }

    func recordAutoSwitchSummary(_ summary: String?) {
        guard collectsHistory else { return }
        storedLastAutoSwitchSummary = summary
        if isLivePublishingEnabled && lastAutoSwitchSummary != summary {
            lastAutoSwitchSummary = summary
        }
    }

    func incrementAutoSwitchCount() {
        storedAutoSwitchCount += 1
        if isLivePublishingEnabled {
            autoSwitchCount = storedAutoSwitchCount
        }
    }

    func clearAll() {
        storedDecisionTimeMs = nil
        storedEditTimeMs = nil
        if decisionTimeMs != nil { decisionTimeMs = nil }
        if editTimeMs != nil { editTimeMs = nil }
        storedRecentCommittedWords.removeAll()
        storedLastDetectionDecision = nil
        storedLastAutoSwitchSummary = nil

        if !currentWordBuffer.isEmpty { currentWordBuffer = "" }
        if !currentKeyCodes.isEmpty { currentKeyCodes = [] }
        if !recentCommittedWords.isEmpty { recentCommittedWords.removeAll() }
        if lastDetectionDecision != nil { lastDetectionDecision = nil }
        if lastAutoSwitchSummary != nil { lastAutoSwitchSummary = nil }
    }
}

/// Central coordinator bridging `PermissionsManager`, `InputSourceManager`, `GlobalKeyMonitor`,
/// `AppExclusionManager` (per-app policies & allowed languages), `RetroactiveCorrector`,
/// `AdaptiveLearningStore`, `TypingContextTracker`, `LanguageDetector`, and `AppSettings`.
@MainActor
final class AppController: ObservableObject {
    let settings: AppSettings
    let permissions: PermissionsManager
    let inputSources: InputSourceManager
    let keyMonitor: GlobalKeyMonitor
    let exclusions: AppExclusionManager
    let corrector: RetroactiveCorrector
    let adaptiveLearner: AdaptiveLearningStore
    let diagnostics = DiagnosticsStore()

    @Published private(set) var currentLanguage: SupportedLanguage?
    @Published private(set) var currentSourceName: String = "Unknown"
    @Published private(set) var isAccessibilityGranted: Bool = false
    @Published private(set) var isMonitoringActive: Bool = false
    @Published private(set) var isSecureInputActive: Bool = false
    @Published private(set) var lastAutoCorrection: LastCorrectionRecord?
    @Published private(set) var frontmostAppName: String?
    @Published private(set) var frontmostBundleID: String?
    @Published private(set) var frontmostSwitchMode: AppSwitchMode = .autoSwitch
    @Published private(set) var isFrontmostAppExcluded: Bool = false
    @Published private(set) var focusedContext: FocusedContextKind = .normal
    @Published private(set) var dotfilesStatusMessage: String?
    @Published private(set) var updateStatusMessage: String?
    @Published private(set) var availableUpdateURL: URL?
    @Published private(set) var isCheckingForUpdates: Bool = false
    @Published private(set) var statusError: String?

    private(set) var isMenuBarPopoverVisible: Bool = false

    // View-bound inputs (kept here instead of @State for CommandLineTools SwiftUI compatibility).
    @Published var selectedPreferencesTab: PreferencesTab = .general
    @Published var customExclusionBundleID: String = ""
    @Published var customExclusionAppName: String = ""
    @Published var customWhitelistWord: String = ""
    @Published var customAlwaysConvertWord: String = ""
    @Published var customAlwaysConvertLanguage: SupportedLanguage = .russian

    private struct ConvertibleWordState {
        let entries: [KeystrokeEntry]
        let currentLanguage: SupportedLanguage
        let currentText: String
        let trailingBoundary: BoundaryKeystroke?
        let hasBeenConverted: Bool
    }

    private let languageDetector: LanguageDetector
    private let focusInspector = FocusContextInspector()
    private let focusInspectionQueue = DispatchQueue(label: "com.switcher.focus-inspector", qos: .userInitiated)
    private let microHUD = MicroHUDController()
    let shortcutRecorder = ShortcutRecorderController()
    let dotfilesStore: DotfilesConfigStore
    private let dotfilesQueue = DispatchQueue(label: "com.switcher.config", qos: .utility)
    private var syncRevision: UInt64 = 0
    private let now: () -> Date
    private var editAnchor: EditAnchor?
    private var applyingCorrectionLayout = false
    private let observeSystem: Bool
    private var cachedMapper: KeycodeLayoutMapper
    private var typingContext = TypingContextTracker()
    private var lastConvertibleWord: ConvertibleWordState?
    private var recentAutoCorrectionForFeedback: LastCorrectionRecord?
    private var perAppLastLanguage: [String: SupportedLanguage] = [:]
    private var dotfilesSyncTask: Task<Void, Never>?
    private var focusCheckWorkItem: DispatchWorkItem?
    private var focusCheckGeneration: UInt64 = 0
    private var typedSinceFocusCheck = false
    private var isApplyingDotfilesImport = false
    private let logger = Logger(subsystem: "com.switcher.app", category: "Switcher")
    private var cancellables: Set<AnyCancellable> = []
    nonisolated(unsafe) private var workspaceObserver: NSObjectProtocol?
    nonisolated(unsafe) private var ipcObservers: [NSObjectProtocol] = []

    init(
        settings: AppSettings = AppSettings(defaults: DotfilesConfigStore.applicationDefaults),
        permissions: PermissionsManager = PermissionsManager(),
        inputSources: InputSourceManager = InputSourceManager(),
        keyMonitor: GlobalKeyMonitor = GlobalKeyMonitor(),
        exclusions: AppExclusionManager = AppExclusionManager(defaults: DotfilesConfigStore.applicationDefaults),
        corrector: RetroactiveCorrector = RetroactiveCorrector(),
        adaptiveLearner: AdaptiveLearningStore = AdaptiveLearningStore(defaults: DotfilesConfigStore.applicationDefaults),
        oracle: any LinguisticOracle = AppleLinguisticOracle.shared,
        dotfilesStore: DotfilesConfigStore = DotfilesConfigStore(),
        now: @escaping () -> Date = Date.init,
        observeSystem: Bool = true
    ) {
        self.dotfilesStore = dotfilesStore
        self.now = now
        self.observeSystem = observeSystem
        self.settings = settings
        self.permissions = permissions
        self.inputSources = inputSources
        self.keyMonitor = keyMonitor
        self.exclusions = exclusions
        self.corrector = corrector
        self.adaptiveLearner = adaptiveLearner
        self.languageDetector = LanguageDetector(oracle: oracle)
        self.cachedMapper = inputSources.makeKeycodeMapper(preferredSourceIDs: settings.preferredSourceIDs)

        self.currentLanguage = inputSources.currentLanguage
        self.currentSourceName = inputSources.currentSource?.localizedName ?? "Unknown"
        self.isAccessibilityGranted = permissions.isAccessibilityGranted
        syncFrontmostAppState()

        configureBindings()
        configureMonitorCallbacks()
        guard observeSystem else { return }
        observeActiveApplicationChanges()
        observeCLINotifications()
        if settings.syncDotfilesConfig && dotfilesStore.exists {
            _ = importDotfilesConfig()
        }
        bootstrapMonitoring()

        // Warm NaturalLanguage embeddings/recognizer off the main thread, and warm NSSpellChecker
        // strictly on @MainActor (yielding between languages) so AppleSpell never stalls startup.
        Task.detached(priority: .utility) {
            oracle.warmUp()
        }
        if let appleOracle = oracle as? AppleLinguisticOracle {
            appleOracle.warmUpSpellCheckerAsync()
        }
    }

    deinit {
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
        let dnc = DistributedNotificationCenter.default()
        for observer in ipcObservers {
            dnc.removeObserver(observer)
        }
    }

    var menuBarBadge: String {
        guard let currentLanguage else { return "--" }
        return currentLanguage.formattedBadge(showFlag: settings.showLanguageFlags)
    }

    var canUndoLastAutoSwitch: Bool {
        lastAutoCorrection != nil
    }

    var sessionIgnoredWords: Set<String> {
        adaptiveLearner.sessionIgnoredWords
    }

    /// Languages displayed in UI: core (EN, RU, HE) plus any extra supported languages installed in macOS.
    var visibleLanguages: [SupportedLanguage] {
        let installed = Set(inputSources.installedSupportedLanguages)
        let core = Set(SupportedLanguage.coreLanguages)
        return SupportedLanguage.allCases.filter { core.contains($0) || installed.contains($0) }
    }

    /// Languages allowed in the current frontmost application (reflects per-app overrides).
    var effectiveCycleLanguagesForFrontmostApp: [SupportedLanguage] {
        exclusions.effectiveCycleLanguages(
            globalCycle: settings.cycleLanguages,
            installed: inputSources.installedSupportedLanguages
        )
    }

    /// Launch at Login status managed via native macOS `SMAppService.mainApp`.
    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                statusError = nil
            } catch {
                statusError = "Launch at Login requires running from Switcher.app bundle (\(error.localizedDescription))."
            }
            objectWillChange.send()
        }
    }

    var isPaused: Bool {
        get { settings.isPaused }
        set { settings.isPaused = newValue }
    }

    func setMenuBarPopoverVisible(_ visible: Bool) {
        guard isMenuBarPopoverVisible != visible else { return }
        isMenuBarPopoverVisible = visible
        updateBufferDiagnosticsActiveState()
    }

    private func updateBufferDiagnosticsActiveState(enabled: Bool? = nil) {
        let enabled = enabled ?? settings.showBufferDiagnostics
        if diagnostics.collectsHistory != enabled {
            // Do not display or commit a partial word typed before the inspector was enabled.
            keyMonitor.resetBuffer(reason: .manualReset)
            diagnostics.collectsHistory = enabled
        }
        let active = isMenuBarPopoverVisible && enabled
        keyMonitor.isBufferDiagnosticsActive = active
        diagnostics.setLivePublishingEnabled(active, bufferSnapshot: active ? keyMonitor.currentWordSnapshot : nil)
    }

    private func setStatusError(_ error: String?) {
        if statusError != error {
            statusError = error
        }
    }

    private func clearLastAutoCorrectionIfNeeded() {
        if lastAutoCorrection != nil {
            lastAutoCorrection = nil
        }
    }

    private func truncatedHUDToken(_ text: String, maxLength: Int = 14) -> String {
        guard text.count > maxLength else { return text }
        return String(text.prefix(maxLength - 1)) + "…"
    }

    /// Implicit "fight-back" learning: if the user manually switches back to the original language
    /// within 5 seconds of an automatic switch, treat it as a false-positive undo so Switcher learns.
    private func recordFightBackUndoIfApplicable(switchingTo targetLanguage: SupportedLanguage) {
        guard let record = lastAutoCorrection ?? recentAutoCorrectionForFeedback,
              record.wasAutomatic,
              record.originalLanguage == targetLanguage,
              now().timeIntervalSince(record.timestamp) <= 5.0 else {
            return
        }
        recentAutoCorrectionForFeedback = nil
        let isSingleWord = !record.originalText.contains(" ")
        adaptiveLearner.recordUndo(
            for: isSingleWord ? record.originalText : "",
            originalLanguage: isSingleWord ? record.originalLanguage : nil,
            falseTargetLanguage: isSingleWord ? record.targetLanguage : nil,
            falseProjectedWord: isSingleWord ? record.convertedText : nil,
            appBundleID: frontmostBundleID
        )
    }

    // MARK: - User Actions

    func selectLanguage(_ language: SupportedLanguage) {
        let preferred = settings.preferredSourceID(for: language)
        let success = inputSources.selectLanguage(language, preferredSourceID: preferred)
        if success {
            setStatusError(nil)
            recordFightBackUndoIfApplicable(switchingTo: language)
            keyMonitor.resetBuffer(reason: .layoutSwitch)
            clearLastAutoCorrectionIfNeeded()
            lastConvertibleWord = nil
            typingContext.clear()
            recordLanguageForCurrentApp(language)
            logger.info("Switched layout to \(language.badge, privacy: .public)")
        } else {
            setStatusError(inputSources.lastSwitchError)
        }
    }

    func cycleLanguage() {
        let previous = inputSources.currentLanguage
        let pool = effectiveCycleLanguagesForFrontmostApp
        if let next = inputSources.cycleToNextLanguage(
            allowedLanguages: pool,
            preferredSourceIDs: settings.preferredSourceIDs
        ) {
            setStatusError(nil)
            recordFightBackUndoIfApplicable(switchingTo: next)
            clearLastAutoCorrectionIfNeeded()
            lastConvertibleWord = nil
            typingContext.clear()
            recordLanguageForCurrentApp(next)
            showHUDIfEnabled(from: previous, to: next)
            logger.info("Cycled layout to \(next.badge, privacy: .public)")
        } else {
            setStatusError(inputSources.lastSwitchError)
        }
    }

    func previewMicroHUD() {
        let current = inputSources.currentLanguage ?? .english
        let next = SupportedLanguage.nextLanguage(after: current, in: visibleLanguages) ?? .russian
        microHUD.show(
            from: current,
            to: next,
            subtitle: "Preview",
            showFlags: settings.showLanguageFlags,
            position: settings.microHUDPosition
        )
    }

    private func showHUDIfEnabled(
        from previous: SupportedLanguage?,
        to target: SupportedLanguage,
        subtitle: String? = nil
    ) {
        guard settings.showMicroHUD else { return }
        microHUD.show(
            from: previous,
            to: target,
            subtitle: subtitle,
            showFlags: settings.showLanguageFlags,
            position: settings.microHUDPosition
        )
    }

    func togglePaused() {
        isPaused.toggle()
    }

    func setFrontmostAppMode(_ mode: AppSwitchMode) {
        guard let bundleID = exclusions.frontmostBundleID else { return }
        if exclusions.activeRule(for: bundleID) != nil {
            exclusions.setRuleMode(bundleIdentifier: bundleID, mode: mode)
        } else {
            exclusions.addRule(
                bundleIdentifier: bundleID,
                displayName: exclusions.frontmostAppName ?? bundleID,
                mode: mode
            )
        }
        syncFrontmostAppState()
        if !settings.isPaused && mode.forcesEnglishOnFocus && inputSources.currentLanguage != .english {
            selectLanguage(.english)
        }
    }

    func toggleLanguageForFrontmostApp(_ language: SupportedLanguage) {
        guard let bundleID = exclusions.frontmostBundleID else { return }
        if exclusions.activeRule(for: bundleID) == nil {
            exclusions.addRule(
                bundleIdentifier: bundleID,
                displayName: exclusions.frontmostAppName ?? bundleID,
                mode: .autoSwitch,
                allowedLanguages: visibleLanguages
            )
        }
        exclusions.toggleLanguage(language, for: bundleID, availablePool: visibleLanguages)
        syncFrontmostAppState()
    }

    func isLanguageAllowedInFrontmostApp(_ language: SupportedLanguage) -> Bool {
        if let allowed = exclusions.frontmostRule?.allowedLanguages {
            return allowed.contains(language)
        }
        return settings.isLanguageEnabled(language)
    }

    func clearSessionIgnoredWords() {
        adaptiveLearner.clearSessionIgnoredWords()
    }

    func permanentlyIgnoreLastAutoCorrectedWord() {
        guard lastAutoCorrection != nil else { return }
        _ = undoLastAutoSwitch(viaImmediateBackspace: false, permanentlyIgnore: true)
    }

    func addAlwaysConvertTargetWord() {
        let target = customAlwaysConvertWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard target.count >= 2 else { return }
        let added = adaptiveLearner.addAlwaysConvertTargetWord(
            target,
            targetLanguage: customAlwaysConvertLanguage,
            sourceLanguages: visibleLanguages,
            mapper: cachedMapper
        )
        if added > 0 {
            customAlwaysConvertWord = ""
            diagnostics.recordAutoSwitchSummary("Always convert → \(target) (\(customAlwaysConvertLanguage.badge))")
        }
    }

    func checkForUpdates() {
        guard !isCheckingForUpdates else { return }
        isCheckingForUpdates = true
        updateStatusMessage = "Checking GitHub Releases…"
        availableUpdateURL = nil

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isCheckingForUpdates = false }
            do {
                let result = try await UpdateChecker.checkLatestRelease(currentVersion: SwitcherCLI.appVersion)
                if result.isUpdateAvailable {
                    self.updateStatusMessage = "Update available: v\(result.latestVersion) (current v\(result.currentVersion))"
                    self.availableUpdateURL = result.releaseURL
                } else {
                    self.updateStatusMessage = "Up to date (v\(result.currentVersion))"
                }
            } catch {
                self.updateStatusMessage = "No published release found yet (or offline)"
            }
        }
    }

    func selectDirectLanguage(isPrimaryEnglish: Bool) {
        let previous = inputSources.currentLanguage
        let target: SupportedLanguage
        if isPrimaryEnglish {
            target = .english
        } else {
            let pool = effectiveCycleLanguagesForFrontmostApp
            target = pool.first(where: { $0 != .english }) ?? .russian
        }
        guard previous != target else { return }
        let preferred = settings.preferredSourceID(for: target)
        if inputSources.selectLanguage(target, preferredSourceID: preferred) {
            setStatusError(nil)
            recordFightBackUndoIfApplicable(switchingTo: target)
            keyMonitor.resetBuffer(reason: .layoutSwitch)
            clearLastAutoCorrectionIfNeeded()
            lastConvertibleWord = nil
            typingContext.clear()
            recordLanguageForCurrentApp(target)
            showHUDIfEnabled(from: previous, to: target)
        }
    }

    func requestAccessibilityPermission() {
        let granted = permissions.requestAccessibilityPrompt()
        if granted {
            startMonitoringIfPossible()
        }
    }

    func openAccessibilitySettings() {
        permissions.openSystemSettingsAccessibility()
    }

    func openKeyboardInputSourcesSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshInputSources() {
        inputSources.refresh()
        rebuildKeycodeMapper()
        setStatusError(inputSources.lastSwitchError)
    }

    func clearDiagnostics() {
        corrector.cancel()
        keyMonitor.resetBuffer(reason: .manualReset)
        diagnostics.clearAll()
        clearLastAutoCorrectionIfNeeded()
        recentAutoCorrectionForFeedback = nil
        lastConvertibleWord = nil
        typingContext.clear()
    }

    func restartMonitoring() {
        keyMonitor.stop()
        if isMonitoringActive { isMonitoringActive = false }
        if permissions.refreshStatus() {
            startMonitoringIfPossible()
        }
    }

    // MARK: - Dotfiles Config Sync (~/.config/switcher/config.json)

    @discardableResult
    func exportDotfilesConfig() -> Bool {
        let snapshot = DotfilesConfigStore.capture(
            settings: settings,
            exclusions: exclusions,
            adaptiveLearner: adaptiveLearner
        )
        do {
            cancelPendingExport()
            try dotfilesQueue.sync { try dotfilesStore.write(snapshot) }
            let msg = "Exported to \(dotfilesStore.configURL.path)"
            if dotfilesStatusMessage != msg { dotfilesStatusMessage = msg }
            setStatusError(nil)
            return true
        } catch {
            setStatusError("Failed to export dotfiles config: \(error.localizedDescription)")
            return false
        }
    }

    @discardableResult
    func importDotfilesConfig() -> Bool {
        guard dotfilesStore.exists else {
            let msg = "No config file found at \(dotfilesStore.configURL.path)"
            if dotfilesStatusMessage != msg { dotfilesStatusMessage = msg }
            return false
        }
        do {
            cancelPendingExport()
            let loaded = try dotfilesQueue.sync { try dotfilesStore.read() }
            applyImportedConfig(loaded)
            dotfilesStatusMessage = "Imported from \(dotfilesStore.configURL.path)"
            setStatusError(nil)
            return true
        } catch {
            setStatusError("Failed to import dotfiles config: \(error.localizedDescription)")
            return false
        }
    }

    private func applyImportedConfig(_ config: SwitcherDotfilesConfig) {
        isApplyingDotfilesImport = true
        defer { isApplyingDotfilesImport = false }
        clearDiagnostics()
        DotfilesConfigStore.apply(config, to: settings, exclusions: exclusions, adaptiveLearner: adaptiveLearner)
        rebuildKeycodeMapper()
        syncFrontmostAppState()
    }

    func importCLIConfig(revision: String, defaults: UserDefaults = DotfilesConfigStore.applicationDefaults) {
        do {
            guard let config = try DotfilesConfigStore.pendingCLIImport(revision: revision, defaults: defaults) else { return }
            cancelPendingExport()
            applyImportedConfig(config)
            if settings.syncDotfilesConfig {
                try dotfilesQueue.sync { try dotfilesStore.write(config) }
            }
            dotfilesStatusMessage = "Applied configuration from CLI"
            setStatusError(nil)
        } catch {
            setStatusError("Could not apply or sync the CLI import: \(error.localizedDescription)")
        }
    }

    private func cancelPendingExport() {
        syncRevision &+= 1
        dotfilesSyncTask?.cancel()
        dotfilesSyncTask = nil
    }

    private func scheduleDotfilesAutoSync() {
        guard !isApplyingDotfilesImport else { return }
        cancelPendingExport()
        let revision = syncRevision
        dotfilesSyncTask = Task { @MainActor [weak self] in
            guard self?.settings.syncDotfilesConfig == true else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, !Task.isCancelled, self.settings.syncDotfilesConfig else { return }
            let snapshot = DotfilesConfigStore.capture(
                settings: self.settings, exclusions: self.exclusions, adaptiveLearner: self.adaptiveLearner
            )
            let store = self.dotfilesStore
            self.dotfilesQueue.async { [weak self] in
                let result = Result { try store.write(snapshot) }
                Task { @MainActor [weak self] in
                    guard let self, self.syncRevision == revision else { return }
                    switch result {
                    case .success:
                        self.dotfilesStatusMessage = "Exported to \(store.configURL.path)"
                    case .failure(let error):
                        self.setStatusError("Failed to export dotfiles config: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    // MARK: - Manual Convert Last Word / Highlighted Selection & Adaptive Quick Undo

    /// Centralize edit outcome handling for both manual and automatic conversions.
    @discardableResult
    private func performEdit(
        from original: String,
        to replacement: String,
        language: SupportedLanguage?,
        selection: Bool = false,
        anchor: EditAnchor? = nil,
        boundary: BoundaryKeystroke? = nil,
        success: @escaping (AppController) -> Void
    ) -> Bool {
        guard !isProtectedContext, !corrector.isInjecting else { return false }
        let started = ProcessInfo.processInfo.systemUptime
        let preferred = language.flatMap { settings.preferredSourceID(for: $0) }
        return corrector.replaceText(
            expectedText: original, replacementText: replacement, selection: selection,
            anchor: anchor, nativeBoundary: boundary, method: settings.textInjectionMethod,
            switchLayout: { [weak self] in
                guard let self, !self.isProtectedContext else { return false }
                guard let language else { return true }
                self.applyingCorrectionLayout = true
                defer { self.applyingCorrectionLayout = false }
                return self.inputSources.selectLanguage(language, preferredSourceID: preferred)
            }
        ) { [weak self] result in
            guard let self else { return }
            self.clearLastAutoCorrectionIfNeeded()
            self.lastConvertibleWord = nil
            self.editAnchor = nil
            self.typingContext.clear()
            switch result {
            case .completed(let anchor):
                guard !self.isProtectedContext else { return }
                self.setStatusError(nil)
                if boundary == nil || boundary?.literalSuffix != nil { self.editAnchor = anchor }
                self.diagnostics.recordEditTime((ProcessInfo.processInfo.systemUptime - started) * 1000)
                success(self)
            case .cancelled:
                break
            case .failed(let error):
                self.setStatusError(error)
            }
        }
    }

    @discardableResult
    func convertLastWord() -> Bool {
        guard !isProtectedContext, !corrector.isInjecting else { return false }

        let candidates = effectiveCycleLanguagesForFrontmostApp
        guard candidates.count >= 2 else { return false }

        // Primary EN <-> RU auto-switch pair gets priority on 1st manual convert press so users don't
        // unintentionally jump into a 3rd layout (e.g., HE); repeated presses cycle through all `candidates`.
        let autoPair = exclusions.effectiveAutoSwitchLanguages(
            globalAutoSwitch: settings.autoSwitchLanguages,
            installed: inputSources.installedSupportedLanguages
        )
        func primaryManualPool(for sourceLang: SupportedLanguage) -> [SupportedLanguage] {
            if autoPair.count >= 2 && autoPair.contains(sourceLang) {
                return autoPair
            }
            return candidates
        }

        // Case 0: Highlighted text selection (multi-word sentence conversion via AXSelectedText).
        if let selected = corrector.readSelection(), (2...600).contains(selected.text.count) {
            let selectedText = selected.text
            let sourceLang = inferScriptLanguage(of: selectedText, candidates: candidates)
                ?? inputSources.currentLanguage
                ?? candidates[0]
            let selectionPool = primaryManualPool(for: sourceLang)
            guard let targetLang = SupportedLanguage.nextLanguage(after: sourceLang, in: selectionPool),
                  targetLang != sourceLang else {
                return false
            }

            let converted = cachedMapper.convertText(selectedText, from: sourceLang, to: targetLang)
            guard converted != selectedText else { return false }

            keyMonitor.resetBuffer(reason: .manualReset)
            return performEdit(
                from: selectedText, to: converted, language: targetLang, selection: true, anchor: selected.anchor
            ) { app in
                app.recentAutoCorrectionForFeedback = nil
                app.recordLanguageForCurrentApp(targetLang)
                app.showHUDIfEnabled(from: sourceLang, to: targetLang, subtitle: "Selection")
                app.diagnostics.recordAutoSwitchSummary("Selection \(sourceLang.badge) → \(targetLang.badge) (\(selectedText.count) chars)")
            }
        }

        let entries = keyMonitor.currentBufferedEntries
        let item: ConvertibleWordState
        if !entries.isEmpty {
            item = ConvertibleWordState(
                entries: entries, currentLanguage: inputSources.currentLanguage ?? candidates[0],
                currentText: entries.map(\.character).joined(), trailingBoundary: nil, hasBeenConverted: false
            )
            keyMonitor.resetBuffer(reason: .manualReset)
        } else if let lastConvertibleWord {
            item = lastConvertibleWord
        } else {
            return false
        }

        let targetLanguage = item.hasBeenConverted
            ? SupportedLanguage.nextLanguage(after: item.currentLanguage, in: candidates)
            : languageDetector.suggestManualTargetLanguage(
                entries: item.entries, currentLanguage: item.currentLanguage,
                candidateLanguages: primaryManualPool(for: item.currentLanguage), mapper: cachedMapper
            )
        guard let target = targetLanguage, target != item.currentLanguage else { return false }
        let converted = cachedMapper.project(item.entries, to: target)
        let suffix = item.trailingBoundary?.literalSuffix ?? ""
        return performEdit(
            from: item.currentText + suffix, to: converted + suffix, language: target, anchor: editAnchor
        ) { app in
            app.recordFightBackUndoIfApplicable(switchingTo: target)
            let learned = !item.hasBeenConverted && app.adaptiveLearner.recordManualConversion(
                from: item.currentText, to: target, convertedWord: converted
            )
            app.recordLanguageForCurrentApp(target)
            let subtitle = "\(app.truncatedHUDToken(item.currentText)) → \(app.truncatedHUDToken(converted))"
            app.showHUDIfEnabled(from: item.currentLanguage, to: target, subtitle: subtitle)
            app.lastConvertibleWord = ConvertibleWordState(
                entries: item.entries, currentLanguage: target, currentText: converted,
                trailingBoundary: item.trailingBoundary, hasBeenConverted: true
            )
            app.diagnostics.recordAutoSwitchSummary(
                "\(learned ? "Learned" : "Manual") \(item.currentLanguage.badge) → \(target.badge): \(item.currentText) → \(converted)"
            )
        }
    }

    @discardableResult
    func undoLastAutoSwitch(viaImmediateBackspace: Bool = false, permanentlyIgnore: Bool = false) -> Bool {
        guard !isProtectedContext, !corrector.isInjecting, let record = lastAutoCorrection,
              let anchor = editAnchor, let suffix = record.trailingBoundary?.literalSuffix else { return false }
        if viaImmediateBackspace {
            guard settings.isQuickBackspaceUndoEnabled else { return false }
            guard (0...4).contains(now().timeIntervalSince(record.timestamp)) else {
                clearLastAutoCorrectionIfNeeded()
                return false
            }
        }
        return performEdit(
            from: record.convertedText + suffix, to: record.originalText + suffix,
            language: record.originalLanguage, anchor: anchor
        ) { app in
            let single = !record.originalText.contains(" ")
            let promoted = app.adaptiveLearner.recordUndo(
                for: single ? record.originalText : "",
                originalLanguage: single ? record.originalLanguage : nil,
                falseTargetLanguage: single ? record.targetLanguage : nil,
                falseProjectedWord: single ? record.convertedText : nil,
                appBundleID: app.frontmostBundleID
            )
            if permanentlyIgnore { app.adaptiveLearner.addPermanentIgnoredWord(record.originalText) }
            app.recordLanguageForCurrentApp(record.originalLanguage)
            app.showHUDIfEnabled(
                from: record.targetLanguage, to: record.originalLanguage,
                subtitle: "Undo → \(app.truncatedHUDToken(record.originalText))"
            )
            app.recentAutoCorrectionForFeedback = nil
            app.lastConvertibleWord = ConvertibleWordState(
                entries: record.originalEntries, currentLanguage: record.originalLanguage,
                currentText: record.originalText, trailingBoundary: record.trailingBoundary, hasBeenConverted: false
            )
            app.diagnostics.recordAutoSwitchSummary(
                promoted || permanentlyIgnore
                    ? "Learned never-switch: \(record.originalText)"
                    : "Restored \(record.originalLanguage.badge): \(record.originalText)"
            )
        }
    }

    // MARK: - Private Setup

    private func inferScriptLanguage(of text: String, candidates: [SupportedLanguage]) -> SupportedLanguage? {
        var cyrillic = 0
        var hebrew = 0
        var arabic = 0
        var latin = 0
        var hasUkrainianSpecific = false

        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (v >= 0x0410 && v <= 0x044F) || v == 0x0401 || v == 0x0451 {
                cyrillic += 1
            } else if v == 0x0404 || v == 0x0454 || v == 0x0406 || v == 0x0456 || v == 0x0407 || v == 0x0457 || v == 0x0490 || v == 0x0491 {
                cyrillic += 1
                hasUkrainianSpecific = true
            } else if v >= 0x05D0 && v <= 0x05EA {
                hebrew += 1
            } else if v >= 0x0621 && v <= 0x064A {
                arabic += 1
            } else if (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) {
                latin += 1
            }
        }

        let maxCount = max(cyrillic, hebrew, arabic, latin)
        guard maxCount > 0 else { return nil }
        if hebrew == maxCount && candidates.contains(.hebrew) { return .hebrew }
        if arabic == maxCount && candidates.contains(.arabic) { return .arabic }
        if cyrillic == maxCount {
            if hasUkrainianSpecific && candidates.contains(.ukrainian) { return .ukrainian }
            if candidates.contains(.russian) { return .russian }
            if candidates.contains(.ukrainian) { return .ukrainian }
        }
        if latin == maxCount && candidates.contains(.english) { return .english }
        return nil
    }

    private func configureBindings() {
        settings.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
                self?.scheduleDotfilesAutoSync()
            }
            .store(in: &cancellables)

        exclusions.objectWillChange
            .sink { [weak self] _ in
                self?.syncFrontmostAppState()
                self?.objectWillChange.send()
                self?.scheduleDotfilesAutoSync()
            }
            .store(in: &cancellables)

        adaptiveLearner.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
                self?.scheduleDotfilesAutoSync()
            }
            .store(in: &cancellables)

        settings.$cycleHotkey
            .sink { [weak self] hotkey in
                self?.keyMonitor.cycleHotkey = hotkey
            }
            .store(in: &cancellables)

        settings.$convertLastWordHotkey
            .sink { [weak self] hotkey in
                self?.keyMonitor.convertLastWordHotkey = hotkey
            }
            .store(in: &cancellables)

        settings.$undoAutoSwitchHotkey
            .sink { [weak self] hotkey in
                self?.keyMonitor.undoAutoSwitchHotkey = hotkey
            }
            .store(in: &cancellables)

        settings.$directLanguageHotkeys
            .sink { [weak self] preset in
                self?.keyMonitor.directLanguageHotkeys = preset
            }
            .store(in: &cancellables)

        settings.$customCycleShortcut
            .sink { [weak self] custom in
                self?.keyMonitor.customCycleShortcut = custom
            }
            .store(in: &cancellables)

        settings.$customConvertShortcut
            .sink { [weak self] custom in
                self?.keyMonitor.customConvertShortcut = custom
            }
            .store(in: &cancellables)

        settings.$customUndoShortcut
            .sink { [weak self] custom in
                self?.keyMonitor.customUndoShortcut = custom
            }
            .store(in: &cancellables)

        shortcutRecorder.onRecordingStateChanged = { [weak self] recording in
            self?.keyMonitor.isRecordingShortcut = recording
        }

        settings.$doubleTapIntervalMs
            .sink { [weak self] interval in
                self?.keyMonitor.doubleTapIntervalMs = interval
            }
            .store(in: &cancellables)

        settings.$isPaused
            .sink { [weak self] paused in
                guard let self else { return }
                self.keyMonitor.isPaused = paused
                if paused {
                    self.cancelFocusChecks()
                    self.corrector.cancel()
                    self.diagnostics.clearAll()
                    self.clearLastAutoCorrectionIfNeeded()
                    self.recentAutoCorrectionForFeedback = nil
                    self.lastConvertibleWord = nil
                    self.typingContext.clear()
                }
            }
            .store(in: &cancellables)

        settings.$showBufferDiagnostics
            .sink { [weak self] enabled in
                self?.updateBufferDiagnosticsActiveState(enabled: enabled)
            }
            .store(in: &cancellables)

        settings.$autoEnglishInLaunchersAndSearch
            .sink { [weak self] enabled in
                if !enabled { self?.cancelFocusChecks() }
            }
            .store(in: &cancellables)

        settings.$preferredSourceIDs
            .combineLatest(inputSources.$sourcesByLanguage)
            .sink { [weak self] ids, sources in
                guard let self else { return }
                self.cachedMapper = self.inputSources.makeKeycodeMapper(preferredSourceIDs: ids, sources: sources)
                self.objectWillChange.send()
            }
            .store(in: &cancellables)

        permissions.$isAccessibilityGranted
            .sink { [weak self] granted in
                guard let self else { return }
                if self.isAccessibilityGranted != granted {
                    self.isAccessibilityGranted = granted
                }
                guard self.observeSystem else { return }
                if granted {
                    self.startMonitoringIfPossible()
                } else {
                    self.keyMonitor.stop()
                    if self.isMonitoringActive {
                        self.isMonitoringActive = false
                    }
                }
            }
            .store(in: &cancellables)

        permissions.onPermissionGranted = { [weak self] in
            self?.startMonitoringIfPossible()
        }

        inputSources.$currentLanguage
            .sink { [weak self] lang in
                guard let self else { return }
                if self.currentLanguage != lang {
                    self.currentLanguage = lang
                }
                if let lang {
                    self.recordLanguageForCurrentApp(lang)
                }
            }
            .store(in: &cancellables)

        inputSources.$currentSource
            .sink { [weak self] source in
                guard let self else { return }
                let name = source?.localizedName ?? "Unknown"
                if self.currentSourceName != name {
                    self.currentSourceName = name
                }
            }
            .store(in: &cancellables)

        inputSources.onLayoutDidChange = { [weak self] _ in
            guard let self, !self.applyingCorrectionLayout else { return }
            self.keyMonitor.resetBuffer(reason: .layoutSwitch)
            self.typingContext.clear()
        }
    }

    private func configureMonitorCallbacks() {
        keyMonitor.cycleHotkey = settings.cycleHotkey
        keyMonitor.convertLastWordHotkey = settings.convertLastWordHotkey
        keyMonitor.undoAutoSwitchHotkey = settings.undoAutoSwitchHotkey
        keyMonitor.directLanguageHotkeys = settings.directLanguageHotkeys
        keyMonitor.customCycleShortcut = settings.customCycleShortcut
        keyMonitor.customConvertShortcut = settings.customConvertShortcut
        keyMonitor.customUndoShortcut = settings.customUndoShortcut
        keyMonitor.doubleTapIntervalMs = settings.doubleTapIntervalMs
        keyMonitor.isPaused = settings.isPaused
        updateBufferDiagnosticsActiveState()

        keyMonitor.onPhysicalInput = { [weak self] in self?.corrector.cancel() }
        if observeSystem {
            keyMonitor.isProtectedAppProvider = {
                AppExclusionManager.isProtectedPasswordManager(
                    bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                )
            }
        }
        keyMonitor.activeLanguageProvider = { [weak self] in
            self?.inputSources.currentLanguage
        }

        keyMonitor.onCycleHotkeyTriggered = { [weak self] in
            self?.cycleLanguage()
        }

        keyMonitor.onDirectLanguageHotkeyTriggered = { [weak self] isEnglish in
            self?.selectDirectLanguage(isPrimaryEnglish: isEnglish)
        }

        keyMonitor.onTypingStarted = { [weak self] in
            self?.typedSinceFocusCheck = true
            self?.microHUD.dismissImmediately()
        }

        keyMonitor.onConvertLastWordHotkey = { [weak self] in
            self?.convertLastWord() ?? false
        }

        keyMonitor.onUndoAutoSwitchHotkey = { [weak self] in
            self?.undoLastAutoSwitch(viaImmediateBackspace: false) ?? false
        }

        keyMonitor.onImmediateBackspaceWhenEmpty = { [weak self] in
            self?.undoLastAutoSwitch(viaImmediateBackspace: true) ?? false
        }

        keyMonitor.onCursorContextInvalidated = { [weak self] reason in
            guard let self else { return }
            self.clearLastAutoCorrectionIfNeeded()
            self.lastConvertibleWord = nil
            self.editAnchor = nil
            if reason != .manualReset {
                self.typingContext.clear()
                self.corrector.cancel()
            }
            if reason == .secureInput || reason == .paused || reason == .appSwitch {
                self.recentAutoCorrectionForFeedback = nil
                self.cancelFocusChecks()
                self.diagnostics.clearAll()
                self.microHUD.dismissImmediately()
            }
        }

        keyMonitor.onFocusContextCheckNeeded = { [weak self] trigger in
            self?.scheduleFocusedContextInspection(trigger: trigger)
        }

        keyMonitor.onBufferUpdated = { [weak self] word, keyCodes in
            guard let self, self.isMenuBarPopoverVisible && self.settings.showBufferDiagnostics else { return }
            self.diagnostics.updateBuffer(word: word, keyCodes: keyCodes)
        }

        keyMonitor.onWordCommitted = { [weak self] committed, boundary in
            guard let self else { return false }
            guard !self.isProtectedContext else { return false }
            self.diagnostics.recordCommittedWord(committed)
            return self.evaluateAndAutoCorrectIfNeeded(committedWord: committed, boundary: boundary)
        }

        keyMonitor.onSecureInputStateChanged = { [weak self] active in
            guard let self else { return }
            if self.isSecureInputActive != active {
                self.isSecureInputActive = active
            }
            if active {
                self.diagnostics.clearAll()
                self.clearLastAutoCorrectionIfNeeded()
                self.recentAutoCorrectionForFeedback = nil
                self.lastConvertibleWord = nil
                self.typingContext.clear()
            }
        }
    }

    private func observeActiveApplicationChanges() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            let name = app?.localizedName
            MainActor.assumeIsolated {
                self?.activateApp(bundleID: bundleID, name: name)
            }
        }
    }

    func activateApp(bundleID: String?, name: String?) {
        if bundleID == "com.switcher.app" || (bundleID != nil && bundleID == Bundle.main.bundleIdentifier) {
            corrector.cancel()
            return
        }
        if let prevBundle = exclusions.frontmostBundleID, let lang = currentLanguage {
            perAppLastLanguage[prevBundle] = lang
        }

        exclusions.updateFrontmostApplication(bundleIdentifier: bundleID, localizedName: name)
        syncFrontmostAppState()
        keyMonitor.resetBuffer(reason: .appSwitch)
        clearLastAutoCorrectionIfNeeded()
        recentAutoCorrectionForFeedback = nil
        lastConvertibleWord = nil
        typingContext.clear()

        guard !settings.isPaused, !isProtectedContext else { return }

        // 1. Force English on Focus (e.g., Terminal, iTerm2, Ghostty, VS Code, Xcode)
        // or Launcher apps (Spotlight, Raycast, Alfred).
        scheduleFocusedContextInspection(trigger: .appActivation)
        if exclusions.frontmostSwitchMode.forcesEnglishOnFocus
            || (settings.autoEnglishInLaunchersAndSearch
                && bundleID.map({ FocusContextInspector.launcherBundleIDs.contains($0) }) == true) {
            if inputSources.currentLanguage != .english {
                let previous = inputSources.currentLanguage
                let preferredID = settings.preferredSourceID(for: .english)
                if inputSources.selectLanguage(.english, preferredSourceID: preferredID) {
                    showHUDIfEnabled(from: previous, to: .english, subtitle: "Force EN")
                }
            }
            return
        }

        // 2. If the current layout is disallowed in this app (e.g. Hebrew in an EN+RU app), switch cleanly.
        let allowedInApp = effectiveCycleLanguagesForFrontmostApp
        if let current = inputSources.currentLanguage,
           !allowedInApp.isEmpty,
           !allowedInApp.contains(current),
           let fallback = allowedInApp.first {
            let preferredID = settings.preferredSourceID(for: fallback)
            _ = inputSources.selectLanguage(fallback, preferredSourceID: preferredID)
            return
        }

        // 3. Optional per-app remembered keyboard layout restoration.
        if settings.rememberLayoutPerApp,
           let newBundle = exclusions.frontmostBundleID,
           let rememberedLang = perAppLastLanguage[newBundle],
           allowedInApp.contains(rememberedLang),
           rememberedLang != inputSources.currentLanguage {
            let preferredID = settings.preferredSourceID(for: rememberedLang)
            _ = inputSources.selectLanguage(rememberedLang, preferredSourceID: preferredID)
        }
    }

    private func observeCLINotifications() {
        let dnc = DistributedNotificationCenter.default()

        let pauseObs = dnc.addObserver(forName: SwitcherIPCNotification.pause, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isPaused = true
            }
        }
        let resumeObs = dnc.addObserver(forName: SwitcherIPCNotification.resume, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isPaused = false
            }
        }
        let toggleObs = dnc.addObserver(forName: SwitcherIPCNotification.togglePause, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.togglePaused()
            }
        }
        let reloadObs = dnc.addObserver(forName: SwitcherIPCNotification.reloadConfig, object: nil, queue: .main) { [weak self] notification in
            guard let revision = notification.object as? String else { return }
            Task { @MainActor [weak self] in
                self?.importCLIConfig(revision: revision)
            }
        }

        ipcObservers = [pauseObs, resumeObs, toggleObs, reloadObs]
    }

    private func cancelFocusChecks() {
        focusCheckGeneration &+= 1
        focusCheckWorkItem?.cancel()
        focusCheckWorkItem = nil
        if focusedContext != .normal { focusedContext = .normal }
    }

    private func scheduleFocusedContextInspection(trigger: FocusCheckTrigger) {
        guard observeSystem, !settings.isPaused, !isProtectedContext,
              settings.autoEnglishInLaunchersAndSearch, permissions.isAccessibilityGranted else {
            if focusedContext != .normal {
                focusedContext = .normal
            }
            return
        }
        focusCheckWorkItem?.cancel()
        focusCheckGeneration &+= 1
        let generation = focusCheckGeneration
        typedSinceFocusCheck = false
        let inspector = focusInspector

        // Run Accessibility IPC off `@MainActor` on a dedicated serial queue with a 40ms AX timeout
        // so slow Electron/browser apps never block the main thread or CGEventTap.
        let workItem = DispatchWorkItem { @Sendable [weak self] in
            let context = inspector.inspectFocusedContext()
            Task { @MainActor [weak self] in
                guard let self, self.focusCheckGeneration == generation else { return }
                self.applyFocusedContextResult(
                    context,
                    trigger: trigger,
                    generation: generation,
                    allowRetry: true
                )
            }
        }
        focusCheckWorkItem = workItem
        focusInspectionQueue.asyncAfter(deadline: .now() + .milliseconds(70), execute: workItem)
    }

    private func applyFocusedContextResult(
        _ context: FocusedContextKind,
        trigger: FocusCheckTrigger,
        generation: UInt64,
        allowRetry: Bool
    ) {
        guard !settings.isPaused, settings.autoEnglishInLaunchersAndSearch,
              !isProtectedContext, generation == focusCheckGeneration else { return }
        let previous = focusedContext
        if focusedContext != context {
            focusedContext = context
        }

        // Switch to EN when entering a launcher/URL/Search bar, or on explicit Cmd+T/L/K/E/Space
        // shortcut or app activation (even if already inside the URL bar after a Russian search).
        // Mouse clicks inside an already-focused URL/Search bar keep the current layout so editing
        // a Russian query with the mouse never yanks the user back to EN.
        // A late focus response can still classify a field, but must not reset
        // the word or layout once typing in that field has begun.
        if context.prefersEnglish && !typedSinceFocusCheck
            && (!previous.prefersEnglish || trigger == .explicitShortcut || trigger == .appActivation) {
            if inputSources.currentLanguage != .english {
                let prevLang = inputSources.currentLanguage
                let preferredID = settings.preferredSourceID(for: .english)
                if inputSources.selectLanguage(.english, preferredSourceID: preferredID) {
                    showHUDIfEnabled(from: prevLang, to: .english, subtitle: context.label)
                    logger.info("Auto-switched to EN for \(context.label ?? "launcher/search", privacy: .public)")
                }
            }
            return
        }

        // New-tab timing guard: Cmd+T in Firefox/Chrome can take 100–180 ms before urlbar-input
        // receives AX focus. Schedule one lightweight follow-up inspection 120 ms later.
        if allowRetry,
           trigger == .explicitShortcut,
           !context.prefersEnglish,
           FocusContextInspector.isBrowser(bundleID: frontmostBundleID) {
            let inspector = focusInspector
            let retryItem = DispatchWorkItem { @Sendable [weak self] in
                let retryContext = inspector.inspectFocusedContext()
                Task { @MainActor [weak self] in
                    guard let self, self.focusCheckGeneration == generation else { return }
                    self.applyFocusedContextResult(
                        retryContext,
                        trigger: trigger,
                        generation: generation,
                        allowRetry: false
                    )
                }
            }
            focusCheckWorkItem = retryItem
            focusInspectionQueue.asyncAfter(deadline: .now() + .milliseconds(120), execute: retryItem)
        }
    }

    private func recordLanguageForCurrentApp(_ language: SupportedLanguage) {
        if let bundleID = exclusions.frontmostBundleID {
            perAppLastLanguage[bundleID] = language
        }
    }

    private var isProtectedContext: Bool {
        isSecureInputActive || keyMonitor.isProtectedApp || keyMonitor.isProtectedAppProvider?() == true
    }

    private func syncFrontmostAppState() {
        keyMonitor.isProtectedApp = AppExclusionManager.isProtectedPasswordManager(bundleIdentifier: exclusions.frontmostBundleID)
        keyMonitor.usesGravePrefix = exclusions.frontmostBundleID == "dev.herdr.app"
        let appName = exclusions.frontmostAppName
        if frontmostAppName != appName { frontmostAppName = appName }

        let bundleID = exclusions.frontmostBundleID
        if frontmostBundleID != bundleID { frontmostBundleID = bundleID }

        let mode = exclusions.frontmostSwitchMode
        if frontmostSwitchMode != mode { frontmostSwitchMode = mode }

        let excluded = exclusions.isFrontmostAppExcluded
        if isFrontmostAppExcluded != excluded { isFrontmostAppExcluded = excluded }
    }

    private func bootstrapMonitoring() {
        if permissions.isAccessibilityGranted {
            startMonitoringIfPossible()
        } else {
            let granted = permissions.requestAccessibilityPrompt()
            if granted {
                startMonitoringIfPossible()
            }
        }
    }

    private func rebuildKeycodeMapper() {
        cachedMapper = inputSources.makeKeycodeMapper(preferredSourceIDs: settings.preferredSourceIDs)
    }

    private func evaluateAndAutoCorrectIfNeeded(
        committedWord: CommittedWord,
        boundary: BoundaryKeystroke
    ) -> Bool {
        let decisionStart = ProcessInfo.processInfo.systemUptime
        // Previous auto-correction was NOT undone or fought back against before the next word committed:
        // gently decay this app's adaptive extra margin.
        if recentAutoCorrectionForFeedback != nil {
            recentAutoCorrectionForFeedback = nil
            adaptiveLearner.recordCleanAutoSwitch(in: frontmostBundleID)
        }

        let activeLanguage = committedWord.activeLanguage ?? inputSources.currentLanguage

        if let activeLang = activeLanguage,
           boundary.literalSuffix != nil {
            lastConvertibleWord = ConvertibleWordState(
                entries: committedWord.entries,
                currentLanguage: activeLang,
                currentText: committedWord.text,
                trailingBoundary: boundary,
                hasBeenConverted: false
            )
        } else {
            lastConvertibleWord = nil
            typingContext.clear()
            editAnchor = nil
            clearLastAutoCorrectionIfNeeded()
        }

        // Suspend auto-switching when paused, disabled, inside excluded/Force-EN app,
        // inside a launcher overlay (Spotlight/Raycast/Alfred), or inside inline `code`.
        // Browser URL/Search bars remain eligible for bilingual auto-switching (dictionary-guarded).
        guard !settings.isPaused,
              settings.isAutoSwitchEnabled,
              !exclusions.isFrontmostAppExcluded,
              !(settings.autoEnglishInLaunchersAndSearch && focusedContext.suspendsAutoSwitching),
              !keyMonitor.isInsideInlineCode,
              !corrector.isInjecting else {
            return false
        }

        // Only evaluate languages enabled for AUTO-SWITCH AND allowed in this app (default: EN ↔ RU only).
        let candidateLanguages = exclusions.effectiveAutoSwitchLanguages(
            globalAutoSwitch: settings.autoSwitchLanguages,
            installed: inputSources.installedSupportedLanguages
        )
        guard candidateLanguages.count >= 2 else {
            return false
        }

        // If the user explicitly switched to a manual-only language (e.g., HE while auto-switch is EN+RU),
        // don't yank them out of Hebrew automatically!
        if let activeLang = activeLanguage, !candidateLanguages.contains(activeLang) {
            return false
        }

        var detectionConfig = settings.detectionConfig
        if settings.autoEnglishInLaunchersAndSearch && focusedContext.requiresDictionaryMatchForAutoSwitch {
            detectionConfig.requireDictionaryMatch = true
        }

        let decision = languageDetector.evaluate(
            committedWord: committedWord,
            currentLanguage: activeLanguage,
            candidateLanguages: candidateLanguages,
            mapper: cachedMapper,
            config: detectionConfig,
            ignoredWords: adaptiveLearner.allIgnoredWords,
            learnedSwitchRules: adaptiveLearner.learnedSwitchRules,
            context: typingContext,
            adaptivePatterns: adaptiveLearner.patternSnapshot(forBundleID: frontmostBundleID)
        )
        diagnostics.recordDetectionDecision(
            decision, elapsedMs: (ProcessInfo.processInfo.systemUptime - decisionStart) * 1000
        )

        guard case .switchTo(let targetLanguage) = decision.action else {
            // Optional double-capital fix (`ПРивет` -> `Привет`, `HEllo` -> `Hello`) when staying in current layout.
            if settings.fixDoubleCapitals,
               settings.isRetroactiveAutoCorrectEnabled,
               boundary.reason.triggersAutoDetection,
               let fixedCapitals = DoubleCapitalFixer.fixIfNeeded(committedWord.text) {
                performEdit(
                    from: committedWord.text, to: fixedCapitals, language: nil, boundary: boundary
                ) { app in
                    app.diagnostics.recordAutoSwitchSummary("Capital fix: \(committedWord.text) → \(fixedCapitals)")
                }
                return false
            }

            if let activeLang = activeLanguage, boundary.literalSuffix != nil {
                let isValidCurrent: Bool
                if committedWord.entries.count <= 2 {
                    isValidCurrent = LanguageLexicons.isStandaloneShortWord(
                        committedWord.text.lowercased(),
                        in: activeLang
                    )
                } else {
                    let currentScore = decision.candidates.first(where: { $0.language == activeLang })
                    isValidCurrent = (currentScore?.isAnyDictionaryMatch ?? false)
                        || ((currentScore?.isStructurallyValid ?? false) && (currentScore?.score ?? -10) > -0.75)
                }
                typingContext.record(
                    text: committedWord.text,
                    entries: committedWord.entries,
                    language: activeLang,
                    wasValidInLanguage: isValidCurrent,
                    trailingBoundaryReason: boundary.reason
                )
            }
            return false
        }

        let preferredID = settings.preferredSourceID(for: targetLanguage)
        let fromBadge = activeLanguage?.badge ?? "--"

        if settings.isRetroactiveAutoCorrectEnabled {
            // Use `resolvedReplacementText` so trailing punctuation is preserved cleanly (`ghbdtn,` -> `привет,`).
            let convertedText = decision.winningCandidate?.resolvedReplacementText
                ?? cachedMapper.project(committedWord.entries, to: targetLanguage)
            let originalText = committedWord.text

            // Terminal and browser editors may expose no writable AX selection.
            // Keep corrections inside this physical key event and preserve the
            // original Space. Do not learn or arm undo from unverified delivery.
            if keyMonitor.replaceAtCurrentSpace(
                word: committedWord, replacement: convertedText, boundary: boundary,
                bundleID: frontmostBundleID, selectLayout: {
                    self.applyingCorrectionLayout = true
                    defer { self.applyingCorrectionLayout = false }
                    return self.inputSources.selectLanguage(targetLanguage, preferredSourceID: preferredID)
                }
            ) {
                setStatusError(nil)
                clearLastAutoCorrectionIfNeeded()
                lastConvertibleWord = nil
                editAnchor = nil
                typingContext.clear()
                recordLanguageForCurrentApp(targetLanguage)
                showHUDIfEnabled(from: activeLanguage, to: targetLanguage)
                return false
            }

            // Two-Word Retroactive Healing: if the immediately preceding 1–2 char Space-delimited token was
            // mistyped in the same layout and projects to a standalone short word in `targetLanguage`
            // (e.g., `yt hf,jnftn` -> `не работает`, `d rjycjkb` -> `в консоли`), heal both words atomically!
            var effectiveOriginalText = originalText
            var effectiveConvertedText = convertedText
            var effectiveEntries = committedWord.entries

            if let activeLang = activeLanguage,
               let prev = typingContext.previousShortHealCandidate,
               prev.language == activeLang {
                let prevProjected = cachedMapper.project(prev.entries, to: targetLanguage)
                if !prevProjected.isEmpty,
                   prevProjected != prev.text,
                   LanguageLexicons.isStandaloneShortWord(prevProjected.lowercased(), in: targetLanguage),
                   !LanguageLexicons.isStandaloneShortWord(prev.text.lowercased(), in: prev.language) {
                    effectiveOriginalText = prev.text + " " + originalText
                    effectiveConvertedText = prevProjected + " " + convertedText
                    effectiveEntries = prev.entries
                        + [KeystrokeEntry(keyCode: WordBuffer.KeyCode.space, modifiers: [], character: " ")]
                        + committedWord.entries
                }
            }

            performEdit(
                from: effectiveOriginalText, to: effectiveConvertedText, language: targetLanguage, boundary: boundary
            ) { app in
                if app.settings.playSoundOnAutoCorrect {
                    NSSound(named: NSSound.Name("Tink"))?.play()
                }
                app.diagnostics.incrementAutoSwitchCount()
                app.recordLanguageForCurrentApp(targetLanguage)
                let canUndo = boundary.literalSuffix != nil && activeLanguage != nil
                let hint = canUndo && app.settings.isQuickBackspaceUndoEnabled ? " · ⌫" : ""
                let subtitle = "\(app.truncatedHUDToken(effectiveOriginalText)) → \(app.truncatedHUDToken(effectiveConvertedText))\(hint)"
                app.showHUDIfEnabled(from: activeLanguage, to: targetLanguage, subtitle: subtitle)
                app.diagnostics.recordAutoSwitchSummary(
                    "\(fromBadge) → \(targetLanguage.badge): \(effectiveOriginalText) → \(effectiveConvertedText)"
                )
                guard boundary.literalSuffix != nil else { return }
                app.typingContext.record(
                    text: convertedText, entries: committedWord.entries, language: targetLanguage,
                    wasValidInLanguage: true, trailingBoundaryReason: boundary.reason
                )
                if let originalLang = activeLanguage {
                    let record = LastCorrectionRecord(
                        originalEntries: effectiveEntries, originalText: effectiveOriginalText,
                        originalLanguage: originalLang, convertedText: effectiveConvertedText,
                        targetLanguage: targetLanguage, trailingBoundary: boundary,
                        wasAutomatic: true, timestamp: app.now()
                    )
                    app.lastAutoCorrection = record
                    app.recentAutoCorrectionForFeedback = record
                }
                app.lastConvertibleWord = ConvertibleWordState(
                    entries: effectiveEntries, currentLanguage: targetLanguage,
                    currentText: effectiveConvertedText, trailingBoundary: boundary, hasBeenConverted: true
                )
            }
            return false
        } else {
            let switched = inputSources.selectLanguage(targetLanguage, preferredSourceID: preferredID)
            if switched {
                setStatusError(nil)
                diagnostics.incrementAutoSwitchCount()
                recordLanguageForCurrentApp(targetLanguage)
                let convertedPreview = decision.winningCandidate?.cleanedWord ?? ""
                let hudSubtitle = convertedPreview.isEmpty
                    ? "Auto"
                    : "\(truncatedHUDToken(committedWord.text)) → \(truncatedHUDToken(convertedPreview))"
                showHUDIfEnabled(from: activeLanguage, to: targetLanguage, subtitle: hudSubtitle)
                diagnostics.recordAutoSwitchSummary("\(fromBadge) → \(targetLanguage.badge): \(committedWord.text) → \(convertedPreview)")
                typingContext.clear()
                logger.info(
                    "Auto-switched \(fromBadge, privacy: .public) -> \(targetLanguage.badge, privacy: .public)"
                )
            } else {
                setStatusError(inputSources.lastSwitchError)
            }
            return false
        }
    }

    private func startMonitoringIfPossible() {
        guard permissions.isAccessibilityGranted else {
            if isMonitoringActive { isMonitoringActive = false }
            return
        }
        let started = keyMonitor.start()
        if isMonitoringActive != started {
            isMonitoringActive = started
        }
        setStatusError(started ? nil : keyMonitor.lastError)
        if started {
            logger.info("GlobalKeyMonitor CGEventTap started successfully.")
        }
    }
}
