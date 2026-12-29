import Foundation
import AppKit

/// Per-application switching behavior mode.
public enum AppSwitchMode: String, CaseIterable, Codable, Identifiable, Sendable {
    /// Normal auto-detection and retroactive correction.
    case autoSwitch = "auto_switch"
    /// Switches to English on focus AND keeps auto-switching active (great for Gemini/Codex CLI prompts in Terminal).
    case forceEnglishWithAutoSwitch = "force_english_with_auto_switch"
    /// Automatically switches to English when focused AND suspends automatic switching (manual hotkeys only).
    case forceEnglishOnFocus = "force_english_on_focus"
    /// Suspends automatic switching while keeping your current layout (manual hotkeys still work).
    case suspendAutoSwitch = "suspend_auto_switch"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .autoSwitch: return "Auto-Switch"
        case .forceEnglishWithAutoSwitch: return "Force EN + Auto-Switch"
        case .forceEnglishOnFocus: return "Force EN (Manual)"
        case .suspendAutoSwitch: return "Suspend Auto-Switch"
        }
    }

    public var shortBadge: String {
        switch self {
        case .autoSwitch: return "Auto"
        case .forceEnglishWithAutoSwitch: return "EN + Auto"
        case .forceEnglishOnFocus: return "Force EN"
        case .suspendAutoSwitch: return "Suspended"
        }
    }

    public var forcesEnglishOnFocus: Bool {
        self == .forceEnglishOnFocus || self == .forceEnglishWithAutoSwitch
    }

    public var suspendsAutoSwitching: Bool {
        self == .suspendAutoSwitch || self == .forceEnglishOnFocus
    }
}

/// Per-application policy controlling switching mode AND optional allowed language subset
/// (e.g., disallow Hebrew in Terminal while keeping EN + RU, or force EN on focus in IDEs).
public struct ExcludedAppRule: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public var displayName: String
    public var isEnabled: Bool
    public var mode: AppSwitchMode
    /// Optional per-app language restriction. `nil` inherits global language settings.
    public var allowedLanguages: [SupportedLanguage]?

    public init(
        bundleIdentifier: String,
        displayName: String,
        isEnabled: Bool = true,
        mode: AppSwitchMode = .suspendAutoSwitch,
        allowedLanguages: [SupportedLanguage]? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.isEnabled = isEnabled
        self.mode = mode
        self.allowedLanguages = allowedLanguages
    }

    // Backwards-compatible decoding for rules saved prior to v0.5.0.
    private enum CodingKeys: String, CodingKey {
        case bundleIdentifier, displayName, isEnabled, mode, allowedLanguages
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.bundleIdentifier = try container.decode(String.self, forKey: .bundleIdentifier)
        self.displayName = try container.decode(String.self, forKey: .displayName)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.mode = try container.decodeIfPresent(AppSwitchMode.self, forKey: .mode) ?? .suspendAutoSwitch
        self.allowedLanguages = try container.decodeIfPresent([SupportedLanguage].self, forKey: .allowedLanguages)
    }

    /// Matches either exact bundle ID or wildcard suffix (e.g., `com.jetbrains.*`).
    public func matches(bundleIdentifier candidate: String) -> Bool {
        guard isEnabled else { return false }
        let normalizedRule = bundleIdentifier.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedCandidate = candidate.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedRule.isEmpty, !normalizedCandidate.isEmpty else { return false }

        if normalizedRule.hasSuffix(".*") {
            let prefix = String(normalizedRule.dropLast(1)) // keeps trailing "."
            return normalizedCandidate.hasPrefix(prefix)
        }
        return normalizedCandidate == normalizedRule
    }
}

/// Manages per-application policies (Auto-Switch / Suspend / Force EN on Focus + per-app allowed languages)
/// and tracks the currently active macOS application.
@MainActor
public final class AppExclusionManager: ObservableObject {
    private static let storageKeyV2 = "switcher.appPolicies.v2"
    private static let storageKeyV1 = "switcher.excludedApps.v1"

    /// Default programmer/DevOps policies: Terminals & IDEs force English on focus and restrict
    /// allowed layouts to English + Russian (omitting Hebrew inside Terminals/IDEs by default).
    public static let defaultRules: [ExcludedAppRule] = [
        ExcludedAppRule(bundleIdentifier: "com.apple.Terminal", displayName: "Terminal", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "com.googlecode.iterm2", displayName: "iTerm2", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "dev.warp.Warp-Stable", displayName: "Warp", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "net.kovidgoyal.kitty", displayName: "kitty", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "com.github.wez.wezterm", displayName: "WezTerm", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "com.mitchellh.ghostty", displayName: "Ghostty", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "dev.herdr.app", displayName: "Herdr", mode: .forceEnglishWithAutoSwitch, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "com.microsoft.VSCode", displayName: "Visual Studio Code", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "com.todesktop.230313mzl4w4u92", displayName: "Cursor", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "com.apple.dt.Xcode", displayName: "Xcode", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian]),
        ExcludedAppRule(bundleIdentifier: "com.jetbrains.*", displayName: "JetBrains IDEs", mode: .forceEnglishOnFocus, allowedLanguages: [.english, .russian])
    ]

    @Published public private(set) var rules: [ExcludedAppRule]
    @Published public private(set) var frontmostBundleID: String?
    @Published public private(set) var frontmostAppName: String?

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // A stored empty array is an explicit choice and takes precedence over legacy rules.
        if let data = defaults.data(forKey: Self.storageKeyV2),
           let decoded = try? JSONDecoder().decode([ExcludedAppRule].self, from: data) {
            self.rules = decoded
        } else if let legacyData = defaults.data(forKey: Self.storageKeyV1),
                  let legacyDecoded = try? JSONDecoder().decode([ExcludedAppRule].self, from: legacyData) {
            self.rules = legacyDecoded
        } else {
            self.rules = Self.defaultRules
        }
        refreshFrontmostApp()
    }

    /// Password managers unconditionally excluded from automatic switching for maximum security.
    /// These cannot be removed by user edits and protect even non-SecureInput fields inside vaults.
    public static let protectedPasswordManagerBundleIDs: Set<String> = [
        "com.apple.Passwords",
        "com.apple.keychainaccess",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
        "in.sinew.Enpass-Desktop",
        "com.dashlane.Dashlane",
        "com.lastpass.LastPass"
    ]

    /// True if `bundleIdentifier` belongs to a hardcoded password manager.
    public static func isProtectedPasswordManager(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        let lower = bundleIdentifier.lowercased()
        return protectedPasswordManagerBundleIDs.contains { $0.lowercased() == lower }
    }

    /// Matching enabled policy rule for `bundleIdentifier`, if any.
    public func activeRule(for bundleIdentifier: String) -> ExcludedAppRule? {
        rules.first { $0.matches(bundleIdentifier: bundleIdentifier) }
    }

    /// Matching enabled policy rule for the current frontmost application.
    public var frontmostRule: ExcludedAppRule? {
        guard let bundleID = frontmostBundleID else { return nil }
        return activeRule(for: bundleID)
    }

    /// Active switching mode for the current frontmost application.
    public var frontmostSwitchMode: AppSwitchMode {
        if Self.isProtectedPasswordManager(bundleIdentifier: frontmostBundleID) {
            return .suspendAutoSwitch
        }
        return frontmostRule?.mode ?? .autoSwitch
    }

    /// True if auto-switching is suspended in the current frontmost application.
    public var isFrontmostAppExcluded: Bool {
        Self.isProtectedPasswordManager(bundleIdentifier: frontmostBundleID)
            || frontmostSwitchMode.suspendsAutoSwitching
    }

    /// True if `bundleIdentifier` has an active policy suspending auto-switching.
    public func isExcluded(bundleIdentifier: String) -> Bool {
        if Self.isProtectedPasswordManager(bundleIdentifier: bundleIdentifier) {
            return true
        }
        return activeRule(for: bundleIdentifier)?.mode.suspendsAutoSwitching ?? false
    }

    /// Effective languages available for manual cycling (`⌥ Space` / `⌘ ⇧ Z`) in the current app.
    public func effectiveCycleLanguages(
        globalCycle: [SupportedLanguage],
        installed: [SupportedLanguage]
    ) -> [SupportedLanguage] {
        let installedSet = Set(installed)
        if let appOverride = frontmostRule?.allowedLanguages, !appOverride.isEmpty {
            let filtered = appOverride.filter { installedSet.contains($0) }
            if !filtered.isEmpty {
                return filtered
            }
        }
        let globalFiltered = globalCycle.filter { installedSet.contains($0) }
        return globalFiltered.isEmpty ? installed : globalFiltered
    }

    /// Effective languages eligible for **automatic** layout switching in the current app.
    public func effectiveAutoSwitchLanguages(
        globalAutoSwitch: [SupportedLanguage],
        installed: [SupportedLanguage]
    ) -> [SupportedLanguage] {
        let installedSet = Set(installed)
        var base = globalAutoSwitch.filter { installedSet.contains($0) }
        if let appOverride = frontmostRule?.allowedLanguages, !appOverride.isEmpty {
            let appSet = Set(appOverride)
            base = base.filter { appSet.contains($0) }
        }
        return base
    }

    public func updateFrontmostApplication(bundleIdentifier: String?, localizedName: String?) {
        if bundleIdentifier == Bundle.main.bundleIdentifier || bundleIdentifier == "com.switcher.app" {
            return
        }
        self.frontmostBundleID = bundleIdentifier
        self.frontmostAppName = localizedName ?? bundleIdentifier
    }

    public func refreshFrontmostApp() {
        let app = NSWorkspace.shared.frontmostApplication
        updateFrontmostApplication(
            bundleIdentifier: app?.bundleIdentifier,
            localizedName: app?.localizedName
        )
    }

    public func addRule(
        bundleIdentifier: String,
        displayName: String,
        mode: AppSwitchMode = .suspendAutoSwitch,
        allowedLanguages: [SupportedLanguage]? = nil
    ) {
        let trimmed = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = rules.firstIndex(where: { $0.bundleIdentifier.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            rules[idx].isEnabled = true
            rules[idx].mode = mode
            if let allowedLanguages {
                rules[idx].allowedLanguages = allowedLanguages
            }
        } else {
            let label = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            rules.append(ExcludedAppRule(
                bundleIdentifier: trimmed,
                displayName: label.isEmpty ? trimmed : label,
                mode: mode,
                allowedLanguages: allowedLanguages
            ))
        }
        persist()
    }

    public func removeRule(bundleIdentifier: String) {
        rules.removeAll { $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame }
        persist()
    }

    public func setRuleEnabled(bundleIdentifier: String, enabled: Bool) {
        guard let idx = rules.firstIndex(where: { $0.bundleIdentifier == bundleIdentifier }) else { return }
        rules[idx].isEnabled = enabled
        persist()
    }

    public func setRuleMode(bundleIdentifier: String, mode: AppSwitchMode) {
        guard let idx = rules.firstIndex(where: { $0.bundleIdentifier == bundleIdentifier }) else { return }
        rules[idx].mode = mode
        persist()
    }

    public func setAllowedLanguages(_ languages: [SupportedLanguage]?, for bundleIdentifier: String) {
        guard let idx = rules.firstIndex(where: { $0.bundleIdentifier == bundleIdentifier }) else { return }
        rules[idx].allowedLanguages = languages
        persist()
    }

    /// Toggles a single language in a rule's per-app allowed language list (creating an explicit
    /// override from `availablePool` if the rule was previously inheriting global languages).
    public func toggleLanguage(
        _ language: SupportedLanguage,
        for bundleIdentifier: String,
        availablePool: [SupportedLanguage]
    ) {
        guard let idx = rules.firstIndex(where: { $0.bundleIdentifier == bundleIdentifier }) else { return }
        var current = rules[idx].allowedLanguages ?? availablePool
        if current.contains(language) {
            guard current.count > 1 else { return } // Keep at least 1 language per app
            current.removeAll { $0 == language }
        } else {
            var next = Set(current)
            next.insert(language)
            current = SupportedLanguage.allCases.filter { next.contains($0) }
        }
        rules[idx].allowedLanguages = current
        persist()
    }

    public func toggleExclusionForFrontmostApp() {
        guard let bundleID = frontmostBundleID else { return }
        if isExcluded(bundleIdentifier: bundleID) {
            if let exactIdx = rules.firstIndex(where: { $0.bundleIdentifier.caseInsensitiveCompare(bundleID) == .orderedSame }) {
                rules[exactIdx].isEnabled = false
                persist()
            } else if let wildcardIdx = rules.firstIndex(where: { $0.matches(bundleIdentifier: bundleID) }) {
                rules[wildcardIdx].isEnabled = false
                persist()
            }
        } else {
            addRule(bundleIdentifier: bundleID, displayName: frontmostAppName ?? bundleID, mode: .suspendAutoSwitch)
        }
    }

    public func resetToDefaults() {
        rules = Self.defaultRules
        persist()
    }

    /// Replaces all per-app policy rules (used when importing from `~/.config/switcher/config.json`).
    public func replaceAllRules(_ newRules: [ExcludedAppRule]) {
        rules = newRules
        persist()
    }

    public func runningUserApps() -> [(bundleID: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> (String, String)? in
                guard let id = app.bundleIdentifier, id != "com.switcher.app" else { return nil }
                return (id, app.localizedName ?? id)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func persist() {
        if let encoded = try? JSONEncoder().encode(rules) {
            defaults.set(encoded, forKey: Self.storageKeyV2)
        }
    }
}
