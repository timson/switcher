import Foundation
import AppKit

/// A single entry in the Phase 3 application exclusion list.
public struct ExcludedAppRule: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public var displayName: String
    public var isEnabled: Bool

    public init(bundleIdentifier: String, displayName: String, isEnabled: Bool = true) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.isEnabled = isEnabled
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

/// Manages the application exclusion list (e.g., Terminals & IDEs where auto-switching is suspended)
/// and tracks the currently active macOS application.
@MainActor
public final class AppExclusionManager: ObservableObject {
    private static let storageKey = "switcher.excludedApps.v1"

    /// Default developer tools & terminals excluded from automatic layout switching.
    public static let defaultRules: [ExcludedAppRule] = [
        ExcludedAppRule(bundleIdentifier: "com.apple.Terminal", displayName: "Terminal"),
        ExcludedAppRule(bundleIdentifier: "com.googlecode.iterm2", displayName: "iTerm2"),
        ExcludedAppRule(bundleIdentifier: "dev.warp.Warp-Stable", displayName: "Warp"),
        ExcludedAppRule(bundleIdentifier: "net.kovidgoyal.kitty", displayName: "kitty"),
        ExcludedAppRule(bundleIdentifier: "com.github.wez.wezterm", displayName: "WezTerm"),
        ExcludedAppRule(bundleIdentifier: "com.mitchellh.ghostty", displayName: "Ghostty"),
        ExcludedAppRule(bundleIdentifier: "com.microsoft.VSCode", displayName: "Visual Studio Code"),
        ExcludedAppRule(bundleIdentifier: "com.todesktop.230313mzl4w4u92", displayName: "Cursor"),
        ExcludedAppRule(bundleIdentifier: "com.apple.dt.Xcode", displayName: "Xcode"),
        ExcludedAppRule(bundleIdentifier: "com.jetbrains.*", displayName: "JetBrains IDEs")
    ]

    @Published public private(set) var rules: [ExcludedAppRule]
    @Published public private(set) var frontmostBundleID: String?
    @Published public private(set) var frontmostAppName: String?

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([ExcludedAppRule].self, from: data),
           !decoded.isEmpty {
            self.rules = decoded
        } else {
            self.rules = Self.defaultRules
        }
        refreshFrontmostApp()
    }

    /// True if the current frontmost app matches an enabled exclusion rule.
    public var isFrontmostAppExcluded: Bool {
        guard let bundleID = frontmostBundleID else { return false }
        return isExcluded(bundleIdentifier: bundleID)
    }

    public func isExcluded(bundleIdentifier: String) -> Bool {
        rules.contains { $0.matches(bundleIdentifier: bundleIdentifier) }
    }

    public func updateFrontmostApplication(bundleIdentifier: String?, localizedName: String?) {
        // Ignore Switcher itself so clicking the menu bar keeps the real target app visible.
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

    public func addRule(bundleIdentifier: String, displayName: String) {
        let trimmed = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = rules.firstIndex(where: { $0.bundleIdentifier.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            rules[idx].isEnabled = true
        } else {
            let label = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            rules.append(ExcludedAppRule(bundleIdentifier: trimmed, displayName: label.isEmpty ? trimmed : label))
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
            addRule(bundleIdentifier: bundleID, displayName: frontmostAppName ?? bundleID)
        }
    }

    public func resetToDefaults() {
        rules = Self.defaultRules
        persist()
    }

    /// Lists currently running regular user apps (excluding Switcher) for one-click adding in Preferences.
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
            defaults.set(encoded, forKey: Self.storageKey)
        }
    }
}
