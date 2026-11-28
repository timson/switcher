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

    @Published private(set) var currentLanguage: SupportedLanguage?
    @Published private(set) var currentSourceName: String = "Unknown"
    @Published private(set) var isAccessibilityGranted: Bool = false
    @Published private(set) var isMonitoringActive: Bool = false
    @Published private(set) var isSecureInputActive: Bool = false
    @Published private(set) var currentWordBuffer: String = ""
    @Published private(set) var currentKeyCodes: [UInt16] = []
    @Published private(set) var recentCommittedWords: [CommittedWord] = []
    @Published private(set) var lastDetectionDecision: DetectionDecision?
    @Published private(set) var lastAutoSwitchSummary: String?
    @Published private(set) var autoSwitchCount: Int = 0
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

    // View-bound inputs (kept here instead of @State for CommandLineTools SwiftUI compatibility).
    @Published var selectedPreferencesTab: PreferencesTab = .general
    @Published var customExclusionBundleID: String = ""
    @Published var customExclusionAppName: String = ""
    @Published var customWhitelistWord: String = ""
    @Published var customAlwaysConvertWord: String = ""
    @Published var customAlwaysConvertLanguage: SupportedLanguage = .russian

    private struct ConvertibleWordState {
        let entries: [KeystrokeEntry]
        var currentLanguage: SupportedLanguage
        var currentText: String
        let trailingBoundary: BoundaryKeystroke?
        var hasBeenConverted: Bool
    }

    private let languageDetector: LanguageDetector
    private let focusInspector = FocusContextInspector()
    private let microHUD = MicroHUDController()
    let shortcutRecorder = ShortcutRecorderController()
    let dotfilesStore = DotfilesConfigStore()
    private var cachedMapper: KeycodeLayoutMapper
    private var typingContext = TypingContextTracker()
    private var lastConvertibleWord: ConvertibleWordState?
    private var perAppLastLanguage: [String: SupportedLanguage] = [:]
    private var dotfilesSyncTask: Task<Void, Never>?
    private var focusCheckTask: Task<Void, Never>?
    private var isApplyingDotfilesImport = false
    private let logger = Logger(subsystem: "com.switcher.app", category: "Switcher")
    private var cancellables: Set<AnyCancellable> = []
    nonisolated(unsafe) private var workspaceObserver: NSObjectProtocol?
    nonisolated(unsafe) private var ipcObservers: [NSObjectProtocol] = []

    init(
        settings: AppSettings = AppSettings(),
        permissions: PermissionsManager = PermissionsManager(),
        inputSources: InputSourceManager = InputSourceManager(),
        keyMonitor: GlobalKeyMonitor = GlobalKeyMonitor(),
        exclusions: AppExclusionManager = AppExclusionManager(),
        corrector: RetroactiveCorrector = RetroactiveCorrector(),
        adaptiveLearner: AdaptiveLearningStore = AdaptiveLearningStore(),
        oracle: any LinguisticOracle = AppleLinguisticOracle.shared
    ) {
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
        observeActiveApplicationChanges()
        observeCLINotifications()
        if settings.syncDotfilesConfig && dotfilesStore.exists {
            _ = importDotfilesConfig()
        }
        bootstrapMonitoring()

        Task.detached(priority: .utility) {
            oracle.warmUp()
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
        set {
            settings.isPaused = newValue
            keyMonitor.isPaused = newValue
            if newValue {
                currentWordBuffer = ""
                currentKeyCodes = []
                lastAutoCorrection = nil
                lastConvertibleWord = nil
                typingContext.clear()
            }
            objectWillChange.send()
        }
    }

    // MARK: - User Actions

    func selectLanguage(_ language: SupportedLanguage) {
        let preferred = settings.preferredSourceID(for: language)
        let success = inputSources.selectLanguage(language, preferredSourceID: preferred)
        if success {
            statusError = nil
            keyMonitor.resetBuffer(reason: .layoutSwitch)
            lastAutoCorrection = nil
            lastConvertibleWord = nil
            typingContext.clear()
            recordLanguageForCurrentApp(language)
            logger.info("Switched layout to \(language.badge, privacy: .public)")
        } else {
            statusError = inputSources.lastSwitchError
        }
    }

    func cycleLanguage() {
        let previous = inputSources.currentLanguage
        let pool = effectiveCycleLanguagesForFrontmostApp
        if let next = inputSources.cycleToNextLanguage(
            allowedLanguages: pool,
            preferredSourceIDs: settings.preferredSourceIDs
        ) {
            statusError = nil
            lastAutoCorrection = nil
            lastConvertibleWord = nil
            typingContext.clear()
            recordLanguageForCurrentApp(next)
            showHUDIfEnabled(from: previous, to: next)
            logger.info("Cycled layout to \(next.badge, privacy: .public)")
        } else {
            statusError = inputSources.lastSwitchError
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
        if mode.forcesEnglishOnFocus && inputSources.currentLanguage != .english {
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
        guard let record = lastAutoCorrection else { return }
        let word = record.originalText
        adaptiveLearner.addPermanentIgnoredWord(word)
        _ = undoLastAutoSwitch(viaImmediateBackspace: false)
        lastAutoSwitchSummary = "Always ignore: \(word)"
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
            lastAutoSwitchSummary = "Always convert → \(target) (\(customAlwaysConvertLanguage.badge))"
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
            statusError = nil
            keyMonitor.resetBuffer(reason: .layoutSwitch)
            lastAutoCorrection = nil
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
        statusError = inputSources.lastSwitchError
    }

    func clearDiagnostics() {
        keyMonitor.resetBuffer(reason: .manualReset)
        currentWordBuffer = ""
        currentKeyCodes = []
        recentCommittedWords.removeAll()
        lastDetectionDecision = nil
        lastAutoSwitchSummary = nil
        lastAutoCorrection = nil
        lastConvertibleWord = nil
        typingContext.clear()
    }

    func restartMonitoring() {
        keyMonitor.stop()
        isMonitoringActive = false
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
            try dotfilesStore.write(snapshot)
            dotfilesStatusMessage = "Exported to \(dotfilesStore.configURL.path)"
            statusError = nil
            return true
        } catch {
            statusError = "Failed to export dotfiles config: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func importDotfilesConfig() -> Bool {
        guard dotfilesStore.exists else {
            dotfilesStatusMessage = "No config file found at \(dotfilesStore.configURL.path)"
            return false
        }
        isApplyingDotfilesImport = true
        defer { isApplyingDotfilesImport = false }
        do {
            let loaded = try dotfilesStore.read()
            DotfilesConfigStore.apply(
                loaded,
                to: settings,
                exclusions: exclusions,
                adaptiveLearner: adaptiveLearner
            )
            rebuildKeycodeMapper()
            syncFrontmostAppState()
            dotfilesStatusMessage = "Imported from \(dotfilesStore.configURL.path)"
            statusError = nil
            return true
        } catch {
            statusError = "Failed to import dotfiles config: \(error.localizedDescription)"
            return false
        }
    }

    private func scheduleDotfilesAutoSync() {
        guard settings.syncDotfilesConfig, !isApplyingDotfilesImport else { return }
        dotfilesSyncTask?.cancel()
        dotfilesSyncTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard let self, !Task.isCancelled, self.settings.syncDotfilesConfig else { return }
            _ = self.exportDotfilesConfig()
        }
    }

    // MARK: - Manual Convert Last Word / Highlighted Selection & Adaptive Quick Undo

    @discardableResult
    func convertLastWord() -> Bool {
        guard !corrector.isInjecting else { return false }

        let candidates = effectiveCycleLanguagesForFrontmostApp
        guard candidates.count >= 2 else { return false }

        // Case 0: Highlighted text selection (multi-word sentence conversion via AXSelectedText).
        if let selectedText = corrector.readSelectedTextViaAccessibility(),
           selectedText.count >= 2, selectedText.count <= 600 {
            let sourceLang = inferScriptLanguage(of: selectedText, candidates: candidates)
                ?? inputSources.currentLanguage
                ?? candidates[0]
            guard let targetLang = SupportedLanguage.nextLanguage(after: sourceLang, in: candidates),
                  targetLang != sourceLang else {
                return false
            }

            let converted = cachedMapper.convertText(selectedText, from: sourceLang, to: targetLang)
            guard converted != selectedText else { return false }

            let preferredID = settings.preferredSourceID(for: targetLang)
            corrector.replaceSelection(
                with: converted,
                targetLanguage: targetLang,
                preferredSourceID: preferredID,
                method: settings.textInjectionMethod,
                inputSources: inputSources
            )
            keyMonitor.resetBuffer(reason: .manualReset)
            lastConvertibleWord = nil
            lastAutoCorrection = nil
            recordLanguageForCurrentApp(targetLang)
            showHUDIfEnabled(from: sourceLang, to: targetLang, subtitle: "Selection")
            lastAutoSwitchSummary = "Selection \(sourceLang.badge) → \(targetLang.badge) (\(selectedText.count) chars)"
            logger.info("Converted selection \(sourceLang.badge, privacy: .public) -> \(targetLang.badge, privacy: .public)")
            return true
        }

        // Case 1: User is mid-word (buffer has active keystrokes).
        let bufferedEntries = keyMonitor.currentBufferedEntries
        if !bufferedEntries.isEmpty {
            let activeLang = inputSources.currentLanguage ?? candidates[0]
            guard let targetLang = languageDetector.suggestManualTargetLanguage(
                entries: bufferedEntries,
                currentLanguage: activeLang,
                candidateLanguages: candidates,
                mapper: cachedMapper
            ) else {
                return false
            }

            let originalText = bufferedEntries.map(\.character).joined()
            let convertedText = cachedMapper.project(bufferedEntries, to: targetLang)
            keyMonitor.resetBuffer(reason: .manualReset)
            currentWordBuffer = ""
            currentKeyCodes = []

            let preferredID = settings.preferredSourceID(for: targetLang)
            corrector.replaceText(
                deleteCount: originalText.count,
                replacementText: convertedText,
                targetLanguage: targetLang,
                preferredSourceID: preferredID,
                replayBoundary: nil,
                method: settings.textInjectionMethod,
                inputSources: inputSources
            )

            let learned = adaptiveLearner.recordManualConversion(from: originalText, to: targetLang)
            recordLanguageForCurrentApp(targetLang)
            showHUDIfEnabled(from: activeLang, to: targetLang, subtitle: "Convert")
            lastConvertibleWord = ConvertibleWordState(
                entries: bufferedEntries,
                currentLanguage: targetLang,
                currentText: convertedText,
                trailingBoundary: nil,
                hasBeenConverted: true
            )
            lastAutoCorrection = nil
            lastAutoSwitchSummary = learned
                ? "Learned \(activeLang.badge) → \(targetLang.badge): \(originalText) → \(convertedText)"
                : "Manual \(activeLang.badge) → \(targetLang.badge): \(originalText) → \(convertedText)"
            logger.info("Manual mid-word convert \(activeLang.badge, privacy: .public) -> \(targetLang.badge, privacy: .public)")
            return true
        }

        // Case 2: Immediately after a word boundary or cycling a previous manual conversion.
        guard var item = lastConvertibleWord else {
            return false
        }

        let targetLang: SupportedLanguage?
        if !item.hasBeenConverted {
            targetLang = languageDetector.suggestManualTargetLanguage(
                entries: item.entries,
                currentLanguage: item.currentLanguage,
                candidateLanguages: candidates,
                mapper: cachedMapper
            )
        } else {
            targetLang = SupportedLanguage.nextLanguage(after: item.currentLanguage, in: candidates)
        }

        guard let target = targetLang, target != item.currentLanguage else {
            return false
        }

        let deleteCount = item.currentText.count + (item.trailingBoundary?.insertedCharacterCount ?? 0)
        let convertedText = cachedMapper.project(item.entries, to: target)
        let previousText = item.currentText
        let previousLang = item.currentLanguage
        let preferredID = settings.preferredSourceID(for: target)

        corrector.replaceText(
            deleteCount: deleteCount,
            replacementText: convertedText,
            targetLanguage: target,
            preferredSourceID: preferredID,
            replayBoundary: item.trailingBoundary,
            method: settings.textInjectionMethod,
            inputSources: inputSources
        )

        var learned = false
        if !item.hasBeenConverted {
            learned = adaptiveLearner.recordManualConversion(from: previousText, to: target)
        }
        recordLanguageForCurrentApp(target)
        showHUDIfEnabled(from: previousLang, to: target, subtitle: "Convert")

        item.currentLanguage = target
        item.currentText = convertedText
        item.hasBeenConverted = true
        lastConvertibleWord = item
        lastAutoCorrection = nil
        lastAutoSwitchSummary = learned
            ? "Learned \(previousLang.badge) → \(target.badge): \(previousText) → \(convertedText)"
            : "Manual \(previousLang.badge) → \(target.badge): \(previousText) → \(convertedText)"
        logger.info("Manual convert \(previousLang.badge, privacy: .public) -> \(target.badge, privacy: .public)")
        return true
    }

    @discardableResult
    func undoLastAutoSwitch(viaImmediateBackspace: Bool = false) -> Bool {
        guard !corrector.isInjecting, let record = lastAutoCorrection else {
            return false
        }

        if viaImmediateBackspace {
            guard settings.isQuickBackspaceUndoEnabled else { return false }
            guard record.trailingBoundary?.reason != .newline else { return false }
            guard Date().timeIntervalSince(record.timestamp) <= 4.0 else {
                lastAutoCorrection = nil
                return false
            }
        }

        let deleteCount = record.replaceableCharacterCount
        let preferredID = settings.preferredSourceID(for: record.originalLanguage)

        corrector.replaceText(
            deleteCount: deleteCount,
            replacementText: record.originalText,
            targetLanguage: record.originalLanguage,
            preferredSourceID: preferredID,
            replayBoundary: record.trailingBoundary,
            method: settings.textInjectionMethod,
            inputSources: inputSources
        )

        let promotedToPermanent = adaptiveLearner.recordUndo(for: record.originalText)
        recordLanguageForCurrentApp(record.originalLanguage)
        showHUDIfEnabled(from: record.targetLanguage, to: record.originalLanguage, subtitle: "Undo")
        typingContext.clear()

        lastAutoCorrection = nil
        lastConvertibleWord = ConvertibleWordState(
            entries: record.originalEntries,
            currentLanguage: record.originalLanguage,
            currentText: record.originalText,
            trailingBoundary: record.trailingBoundary,
            hasBeenConverted: false
        )
        lastAutoSwitchSummary = promotedToPermanent
            ? "Learned never-switch: \(record.originalText)"
            : "Undone → restored \(record.originalLanguage.badge): \(record.originalText)"
        logger.info("Undid auto-switch back to \(record.originalLanguage.badge, privacy: .public)")
        return true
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
                self?.keyMonitor.isPaused = paused
                if paused {
                    self?.currentWordBuffer = ""
                    self?.currentKeyCodes = []
                    self?.lastAutoCorrection = nil
                    self?.lastConvertibleWord = nil
                    self?.typingContext.clear()
                }
            }
            .store(in: &cancellables)

        settings.$preferredSourceIDs
            .sink { [weak self] _ in
                self?.rebuildKeycodeMapper()
            }
            .store(in: &cancellables)

        permissions.$isAccessibilityGranted
            .sink { [weak self] granted in
                self?.isAccessibilityGranted = granted
                if granted {
                    self?.startMonitoringIfPossible()
                } else {
                    self?.keyMonitor.stop()
                    self?.isMonitoringActive = false
                }
            }
            .store(in: &cancellables)

        permissions.onPermissionGranted = { [weak self] in
            self?.startMonitoringIfPossible()
        }

        inputSources.$currentLanguage
            .sink { [weak self] lang in
                self?.currentLanguage = lang
                if let lang {
                    self?.recordLanguageForCurrentApp(lang)
                }
            }
            .store(in: &cancellables)

        inputSources.$currentSource
            .sink { [weak self] source in
                self?.currentSourceName = source?.localizedName ?? "Unknown"
            }
            .store(in: &cancellables)

        inputSources.$sourcesByLanguage
            .sink { [weak self] _ in
                self?.rebuildKeycodeMapper()
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        inputSources.onLayoutDidChange = { [weak self] _ in
            guard let self, !self.corrector.isInjecting else { return }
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
            self.lastAutoCorrection = nil
            switch reason {
            case .mouseClick, .navigation, .shortcut, .appSwitch, .secureInput, .layoutSwitch, .space:
                self.lastConvertibleWord = nil
                if reason != .space {
                    self.typingContext.clear()
                }
            default:
                break
            }
        }

        keyMonitor.onFocusContextCheckNeeded = { [weak self] delayed in
            self?.scheduleFocusedContextInspection(delayed: delayed)
        }

        keyMonitor.onBufferUpdated = { [weak self] word, keyCodes in
            guard let self, self.settings.showBufferDiagnostics else { return }
            self.currentWordBuffer = word
            self.currentKeyCodes = keyCodes
        }

        keyMonitor.onWordCommitted = { [weak self] committed, boundary in
            guard let self else { return false }
            self.recentCommittedWords.insert(committed, at: 0)
            if self.recentCommittedWords.count > 8 {
                self.recentCommittedWords.removeLast(self.recentCommittedWords.count - 8)
            }
            return self.evaluateAndAutoCorrectIfNeeded(committedWord: committed, boundary: boundary)
        }

        keyMonitor.onSecureInputStateChanged = { [weak self] active in
            guard let self else { return }
            self.isSecureInputActive = active
            if active {
                self.currentWordBuffer = ""
                self.currentKeyCodes = []
                self.lastAutoCorrection = nil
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
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let prevBundle = self.exclusions.frontmostBundleID, let lang = self.currentLanguage {
                    self.perAppLastLanguage[prevBundle] = lang
                }

                self.exclusions.updateFrontmostApplication(bundleIdentifier: bundleID, localizedName: name)
                self.syncFrontmostAppState()
                self.keyMonitor.resetBuffer(reason: .appSwitch)
                self.lastAutoCorrection = nil
                self.lastConvertibleWord = nil
                self.typingContext.clear()

                // 1. Force English on Focus (e.g., Terminal, iTerm2, Ghostty, VS Code, Xcode)
                // or Launcher apps (Spotlight, Raycast, Alfred).
                self.scheduleFocusedContextInspection(delayed: true)
                if self.exclusions.frontmostSwitchMode.forcesEnglishOnFocus
                    || (self.settings.autoEnglishInLaunchersAndSearch
                        && bundleID.map({ FocusContextInspector.launcherBundleIDs.contains($0) }) == true) {
                    if self.inputSources.currentLanguage != .english {
                        let previous = self.inputSources.currentLanguage
                        let preferredID = self.settings.preferredSourceID(for: .english)
                        if self.inputSources.selectLanguage(.english, preferredSourceID: preferredID) {
                            self.showHUDIfEnabled(from: previous, to: .english, subtitle: "Force EN")
                        }
                    }
                    return
                }

                // 2. If the current layout is disallowed in this app (e.g. Hebrew in an EN+RU app), switch cleanly.
                let allowedInApp = self.effectiveCycleLanguagesForFrontmostApp
                if let current = self.inputSources.currentLanguage,
                   !allowedInApp.isEmpty,
                   !allowedInApp.contains(current),
                   let fallback = allowedInApp.first {
                    let preferredID = self.settings.preferredSourceID(for: fallback)
                    _ = self.inputSources.selectLanguage(fallback, preferredSourceID: preferredID)
                    return
                }

                // 3. Optional per-app remembered keyboard layout restoration.
                if self.settings.rememberLayoutPerApp,
                   let newBundle = self.exclusions.frontmostBundleID,
                   let rememberedLang = self.perAppLastLanguage[newBundle],
                   allowedInApp.contains(rememberedLang),
                   rememberedLang != self.inputSources.currentLanguage {
                    let preferredID = self.settings.preferredSourceID(for: rememberedLang)
                    _ = self.inputSources.selectLanguage(rememberedLang, preferredSourceID: preferredID)
                }
            }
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
        let reloadObs = dnc.addObserver(forName: SwitcherIPCNotification.reloadConfig, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                _ = self?.importDotfilesConfig()
            }
        }

        ipcObservers = [pauseObs, resumeObs, toggleObs, reloadObs]
    }

    private func scheduleFocusedContextInspection(delayed: Bool) {
        guard settings.autoEnglishInLaunchersAndSearch, permissions.isAccessibilityGranted else {
            focusedContext = .normal
            return
        }
        focusCheckTask?.cancel()
        // Always run AX inspection asynchronously off the synchronous CGEventTap return path
        // so busy Electron/browser apps can never introduce keystroke latency.
        focusCheckTask = Task { @MainActor [weak self] in
            if delayed {
                try? await Task.sleep(nanoseconds: 70_000_000)
            }
            guard let self, !Task.isCancelled else { return }
            self.applyFocusedContextInspection()
        }
    }

    private func applyFocusedContextInspection() {
        let context = focusInspector.inspectFocusedContext()
        let previous = focusedContext
        focusedContext = context

        // Transitioning into Spotlight, Raycast, Alfred, or a Search/URL bar -> auto-switch to EN.
        if context.prefersEnglish && !previous.prefersEnglish {
            if inputSources.currentLanguage != .english {
                let prevLang = inputSources.currentLanguage
                let preferredID = settings.preferredSourceID(for: .english)
                if inputSources.selectLanguage(.english, preferredSourceID: preferredID) {
                    showHUDIfEnabled(from: prevLang, to: .english, subtitle: context.label)
                    logger.info("Auto-switched to EN for \(context.label ?? "launcher/search", privacy: .public)")
                }
            }
        }
    }

    private func recordLanguageForCurrentApp(_ language: SupportedLanguage) {
        if let bundleID = exclusions.frontmostBundleID {
            perAppLastLanguage[bundleID] = language
        }
    }

    private func syncFrontmostAppState() {
        frontmostAppName = exclusions.frontmostAppName
        frontmostBundleID = exclusions.frontmostBundleID
        frontmostSwitchMode = exclusions.frontmostSwitchMode
        isFrontmostAppExcluded = exclusions.isFrontmostAppExcluded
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
        let activeLanguage = committedWord.activeLanguage ?? inputSources.currentLanguage

        if let activeLang = activeLanguage,
           boundary.reason == .space || boundary.reason == .tab || boundary.reason == .punctuation {
            lastConvertibleWord = ConvertibleWordState(
                entries: committedWord.entries,
                currentLanguage: activeLang,
                currentText: committedWord.text,
                trailingBoundary: boundary,
                hasBeenConverted: false
            )
        } else {
            lastConvertibleWord = nil
            if boundary.reason == .escape || boundary.reason == .newline {
                typingContext.clear()
            }
        }

        // Suspend auto-switching when paused, disabled, inside excluded/Force-EN app,
        // inside a launcher/URL search bar, or inside inline `code`.
        guard !settings.isPaused,
              settings.isAutoSwitchEnabled,
              !exclusions.isFrontmostAppExcluded,
              !(settings.autoEnglishInLaunchersAndSearch && focusedContext.prefersEnglish),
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

        let decision = languageDetector.evaluate(
            committedWord: committedWord,
            currentLanguage: activeLanguage,
            candidateLanguages: candidateLanguages,
            mapper: cachedMapper,
            config: settings.detectionConfig,
            ignoredWords: adaptiveLearner.allIgnoredWords,
            learnedSwitchRules: adaptiveLearner.learnedSwitchRules,
            context: typingContext
        )
        self.lastDetectionDecision = decision

        guard case .switchTo(let targetLanguage) = decision.action else {
            // Optional double-capital fix (`ПРивет` -> `Привет`, `HEllo` -> `Hello`) when staying in current layout.
            if settings.fixDoubleCapitals,
               settings.isRetroactiveAutoCorrectEnabled,
               boundary.reason.triggersAutoDetection,
               let fixedCapitals = DoubleCapitalFixer.fixIfNeeded(committedWord.text) {
                corrector.replaceText(
                    deleteCount: committedWord.text.count,
                    replacementText: fixedCapitals,
                    targetLanguage: nil,
                    preferredSourceID: nil,
                    replayBoundary: boundary,
                    method: settings.textInjectionMethod,
                    inputSources: inputSources
                )
                lastAutoSwitchSummary = "Capital fix: \(committedWord.text) → \(fixedCapitals)"
                return true
            }

            if let activeLang = activeLanguage, boundary.reason != .escape && boundary.reason != .newline {
                let currentScore = decision.candidates.first(where: { $0.language == activeLang })
                let isValidCurrent = (currentScore?.isAnyDictionaryMatch ?? false)
                    || ((currentScore?.isStructurallyValid ?? false) && (currentScore?.score ?? -10) > -0.75)
                typingContext.record(
                    text: committedWord.text,
                    entries: committedWord.entries,
                    language: activeLang,
                    wasValidInLanguage: isValidCurrent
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

            corrector.replaceText(
                deleteCount: originalText.count,
                replacementText: convertedText,
                targetLanguage: targetLanguage,
                preferredSourceID: preferredID,
                replayBoundary: boundary,
                method: settings.textInjectionMethod,
                inputSources: inputSources
            )

            if settings.playSoundOnAutoCorrect {
                NSSound(named: NSSound.Name("Tink"))?.play()
            }

            autoSwitchCount += 1
            statusError = nil
            recordLanguageForCurrentApp(targetLanguage)
            showHUDIfEnabled(from: activeLanguage, to: targetLanguage, subtitle: "Auto")
            lastAutoSwitchSummary = "\(fromBadge) → \(targetLanguage.badge): \(originalText) → \(convertedText)"

            typingContext.clear()
            if boundary.reason != .newline {
                typingContext.record(
                    text: convertedText,
                    entries: committedWord.entries,
                    language: targetLanguage,
                    wasValidInLanguage: true
                )
            }

            if let originalLang = activeLanguage {
                lastAutoCorrection = LastCorrectionRecord(
                    originalEntries: committedWord.entries,
                    originalText: originalText,
                    originalLanguage: originalLang,
                    convertedText: convertedText,
                    targetLanguage: targetLanguage,
                    trailingBoundary: boundary,
                    wasAutomatic: true
                )
            }

            if boundary.reason != .newline {
                lastConvertibleWord = ConvertibleWordState(
                    entries: committedWord.entries,
                    currentLanguage: targetLanguage,
                    currentText: convertedText,
                    trailingBoundary: boundary,
                    hasBeenConverted: true
                )
            } else {
                lastConvertibleWord = nil
            }

            logger.info(
                "Auto-corrected \(fromBadge, privacy: .public) -> \(targetLanguage.badge, privacy: .public) in \(String(format: "%.2f", decision.evaluationTimeMs), privacy: .public)ms"
            )
            return true
        } else {
            let switched = inputSources.selectLanguage(targetLanguage, preferredSourceID: preferredID)
            if switched {
                statusError = nil
                autoSwitchCount += 1
                recordLanguageForCurrentApp(targetLanguage)
                showHUDIfEnabled(from: activeLanguage, to: targetLanguage, subtitle: "Auto")
                let convertedPreview = decision.winningCandidate?.cleanedWord ?? ""
                lastAutoSwitchSummary = "\(fromBadge) → \(targetLanguage.badge): \(committedWord.text) → \(convertedPreview)"
                typingContext.clear()
                logger.info(
                    "Auto-switched \(fromBadge, privacy: .public) -> \(targetLanguage.badge, privacy: .public)"
                )
            } else {
                statusError = inputSources.lastSwitchError
            }
            return false
        }
    }

    private func startMonitoringIfPossible() {
        guard permissions.isAccessibilityGranted else {
            isMonitoringActive = false
            return
        }
        let started = keyMonitor.start()
        isMonitoringActive = started
        statusError = started ? nil : keyMonitor.lastError
        if started {
            logger.info("GlobalKeyMonitor CGEventTap started successfully.")
        }
    }
}
