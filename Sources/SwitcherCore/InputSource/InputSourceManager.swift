import Foundation
import Carbon

/// Value representation of a macOS keyboard input source.
public struct InputSourceDescriptor: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let localizedName: String
    public let languageCodes: [String]
    public let language: SupportedLanguage?

    public init(
        id: String,
        localizedName: String,
        languageCodes: [String],
        language: SupportedLanguage?
    ) {
        self.id = id
        self.localizedName = localizedName
        self.languageCodes = languageCodes
        self.language = language
    }
}

/// Manages macOS keyboard input sources via Carbon Text Input Source Services (TIS).
@MainActor
public final class InputSourceManager: ObservableObject {
    @Published public private(set) var currentSource: InputSourceDescriptor?
    @Published public private(set) var currentLanguage: SupportedLanguage?
    @Published public private(set) var enabledSources: [InputSourceDescriptor] = []
    @Published public private(set) var sourcesByLanguage: [SupportedLanguage: [InputSourceDescriptor]] = [:]
    @Published public private(set) var lastSwitchError: String?

    /// Invoked whenever the active keyboard layout changes (either externally or via Switcher).
    public var onLayoutDidChange: ((SupportedLanguage?) -> Void)?

    private var layoutDataBySourceID: [String: Data] = [:]
    nonisolated(unsafe) private var notificationObservers: [NSObjectProtocol] = []

    public init() {
        refresh()
        startObservingSystemNotifications()
    }

    deinit {
        let center = DistributedNotificationCenter.default()
        for observer in notificationObservers {
            center.removeObserver(observer)
        }
    }

    /// Languages currently installed & enabled in macOS System Settings -> Keyboard -> Input Sources.
    public var installedSupportedLanguages: [SupportedLanguage] {
        SupportedLanguage.allCases.filter { !(sourcesByLanguage[$0] ?? []).isEmpty }
    }

    /// Re-reads enabled keyboard input sources, caches their `UCKeyboardLayout` data for Phase 2
    /// multi-layout projection, and refreshes the currently selected input source from TIS.
    public func refresh() {
        let liveEnabled = fetchLiveEnabledKeyboardSources()
        var descriptors: [InputSourceDescriptor] = []
        var cachedLayouts: [String: Data] = [:]

        for liveSource in liveEnabled {
            guard let descriptor = Self.describe(source: liveSource) else { continue }
            descriptors.append(descriptor)
            if let uchrData = Self.unicodeKeyLayoutData(liveSource) {
                cachedLayouts[descriptor.id] = uchrData
            }
        }

        self.enabledSources = descriptors
        self.layoutDataBySourceID = cachedLayouts

        var grouped: [SupportedLanguage: [InputSourceDescriptor]] = [:]
        for descriptor in descriptors {
            if let lang = descriptor.language {
                grouped[lang, default: []].append(descriptor)
            }
        }
        self.sourcesByLanguage = grouped

        updateCurrentInputSource()
    }

    /// Builds a `KeycodeLayoutMapper` backed by the live `UCKeyboardLayout` bytes of the user's
    /// enabled EN/RU/HE macOS input sources (automatically adapting to Russian Phonetic, Russian PC,
    /// Hebrew QWERTY, etc.), with static ANSI fallbacks.
    public func makeKeycodeMapper(preferredSourceIDs: [String: String] = [:]) -> KeycodeLayoutMapper {
        var mappingSources: [SupportedLanguage: LayoutMappingSource] = [:]

        for language in SupportedLanguage.allCases {
            let candidates = sourcesByLanguage[language] ?? []
            let preferredID = preferredSourceIDs[language.rawValue]
            let chosen = candidates.first(where: { $0.id == preferredID }) ?? candidates.first

            if let chosen {
                let fallback = StaticLayoutProfile.profile(forSourceID: chosen.id, language: language)
                if let uchr = layoutDataBySourceID[chosen.id] {
                    mappingSources[language] = .uchrData(uchr, fallback: fallback)
                } else {
                    mappingSources[language] = .staticProfile(fallback)
                }
            } else {
                mappingSources[language] = .staticProfile(StaticLayoutProfile.defaultProfile(for: language))
            }
        }

        return KeycodeLayoutMapper(
            sources: mappingSources,
            keyboardType: UInt32(LMGetKbdType())
        )
    }

    /// Switches immediately to the requested language using `TISSelectInputSource`.
    /// Prefers `preferredSourceID` if installed, then any enabled layout for that language,
    /// and finally falls back to `TISCopyInputSourceForLanguage`.
    @discardableResult
    public func selectLanguage(
        _ language: SupportedLanguage,
        preferredSourceID: String? = nil
    ) -> Bool {
        guard let targetSource = resolveLiveInputSource(
            for: language,
            preferredSourceID: preferredSourceID
        ) else {
            lastSwitchError = "\(language.displayName) keyboard layout is not enabled in System Settings."
            return false
        }

        let status = TISSelectInputSource(targetSource)
        if status == noErr {
            lastSwitchError = nil
            updateCurrentInputSource()
            return true
        } else {
            lastSwitchError = "TISSelectInputSource failed with OSStatus \(status)."
            return false
        }
    }

    /// Switches directly to a specific macOS Input Source ID (e.g., `com.apple.keylayout.Russian-Phonetic`).
    @discardableResult
    public func selectInputSource(withID sourceID: String) -> Bool {
        let liveSources = fetchLiveEnabledKeyboardSources()
        guard let match = liveSources.first(where: { Self.stringProperty($0, key: kTISPropertyInputSourceID) == sourceID }) else {
            lastSwitchError = "Input source \(sourceID) is not currently enabled."
            return false
        }

        let status = TISSelectInputSource(match)
        if status == noErr {
            lastSwitchError = nil
            updateCurrentInputSource()
            return true
        } else {
            lastSwitchError = "TISSelectInputSource failed with OSStatus \(status)."
            return false
        }
    }

    /// Cycles to the next enabled language in `allowedLanguages` (filtered to languages installed in macOS).
    @discardableResult
    public func cycleToNextLanguage(
        allowedLanguages: [SupportedLanguage],
        preferredSourceIDs: [String: String] = [:]
    ) -> SupportedLanguage? {
        let installedSet = Set(installedSupportedLanguages)
        let cyclePool = allowedLanguages.filter { installedSet.contains($0) }
        let candidates = cyclePool.isEmpty ? installedSupportedLanguages : cyclePool

        guard let next = SupportedLanguage.nextLanguage(after: currentLanguage, in: candidates) else {
            lastSwitchError = "No supported (EN/RU/HE) keyboard input sources found."
            return nil
        }

        let preferredID = preferredSourceIDs[next.rawValue]
        return selectLanguage(next, preferredSourceID: preferredID) ? next : nil
    }

    // MARK: - Private TIS Helpers

    private func startObservingSystemNotifications() {
        let center = DistributedNotificationCenter.default()

        let selectedName = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
        let selectedObserver = center.addObserver(
            forName: selectedName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateCurrentInputSource()
            }
        }

        let enabledName = Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String)
        let enabledObserver = center.addObserver(
            forName: enabledName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }

        notificationObservers = [selectedObserver, enabledObserver]
    }

    private func updateCurrentInputSource() {
        guard let currentUnmanaged = TISCopyCurrentKeyboardInputSource() else {
            currentSource = nil
            currentLanguage = nil
            return
        }
        let tisSource = currentUnmanaged.takeRetainedValue()
        let descriptor = Self.describe(source: tisSource)
        let previousLanguage = currentLanguage

        self.currentSource = descriptor
        self.currentLanguage = descriptor?.language

        if previousLanguage != self.currentLanguage {
            onLayoutDidChange?(self.currentLanguage)
        }
    }

    private func resolveLiveInputSource(
        for language: SupportedLanguage,
        preferredSourceID: String?
    ) -> TISInputSource? {
        let enabled = fetchLiveEnabledKeyboardSources()

        // 1. Exact user-preferred source ID if it matches an enabled source.
        if let preferredSourceID,
           let preferred = enabled.first(where: { Self.stringProperty($0, key: kTISPropertyInputSourceID) == preferredSourceID }) {
            return preferred
        }

        // 2. First enabled keyboard source matching this language.
        if let matchingEnabled = enabled.first(where: { Self.describe(source: $0)?.language == language }) {
            return matchingEnabled
        }

        // 3. Fallback to Carbon `TISCopyInputSourceForLanguage`.
        if let fallback = TISCopyInputSourceForLanguage(language.tisLanguageCode as CFString)?.takeRetainedValue() {
            return fallback
        }

        return nil
    }

    private func fetchLiveEnabledKeyboardSources() -> [TISInputSource] {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable: kCFBooleanTrue as Any,
            kTISPropertyInputSourceIsEnabled: kCFBooleanTrue as Any
        ]

        guard let cfArray = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() else {
            return []
        }

        guard let sources = cfArray as? [TISInputSource] else {
            return []
        }

        return sources
    }

    private static func describe(source: TISInputSource) -> InputSourceDescriptor? {
        guard let sourceID = stringProperty(source, key: kTISPropertyInputSourceID) else {
            return nil
        }
        let localizedName = stringProperty(source, key: kTISPropertyLocalizedName) ?? sourceID
        let languageCodes = stringArrayProperty(source, key: kTISPropertyInputSourceLanguages)
        let matchedLanguage = SupportedLanguage.match(sourceID: sourceID, languageCodes: languageCodes)

        return InputSourceDescriptor(
            id: sourceID,
            localizedName: localizedName,
            languageCodes: languageCodes,
            language: matchedLanguage
        )
    }

    private static func stringProperty(_ source: TISInputSource, key: CFString) -> String? {
        guard let rawPtr = TISGetInputSourceProperty(source, key) else {
            return nil
        }
        return Unmanaged<CFString>.fromOpaque(rawPtr).takeUnretainedValue() as String
    }

    private static func stringArrayProperty(_ source: TISInputSource, key: CFString) -> [String] {
        guard let rawPtr = TISGetInputSourceProperty(source, key) else {
            return []
        }
        let array = Unmanaged<CFArray>.fromOpaque(rawPtr).takeUnretainedValue()
        return (array as? [String]) ?? []
    }

    private static func unicodeKeyLayoutData(_ source: TISInputSource) -> Data? {
        guard let rawPtr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let cfData = Unmanaged<CFData>.fromOpaque(rawPtr).takeUnretainedValue()
        return cfData as Data
    }
}
