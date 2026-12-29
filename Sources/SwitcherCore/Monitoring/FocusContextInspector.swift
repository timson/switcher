import Foundation
import AppKit
import ApplicationServices

/// Reason why a focus-context inspection was scheduled.
public enum FocusCheckTrigger: Equatable, Sendable {
    case mouseClick
    case explicitShortcut
    case appActivation
}

/// Classification of the currently focused macOS UI context inspected via Accessibility.
public enum FocusedContextKind: Equatable, Sendable {
    case normal
    case launcher(appName: String, bundleID: String)
    case searchOrURLField(detail: String)

    public var prefersEnglish: Bool {
        switch self {
        case .normal: return false
        case .launcher, .searchOrURLField: return true
        }
    }

    /// Launchers (Spotlight, Raycast, Alfred) suspend auto-switching completely, whereas
    /// browser URL/search bars start in English while still allowing bilingual search queries.
    public var suspendsAutoSwitching: Bool {
        switch self {
        case .launcher: return true
        case .normal, .searchOrURLField: return false
        }
    }

    /// URL/search bars require a dictionary match (or learned/cross-script recovery) before
    /// auto-switching so partial hostnames, brands, and URLs never false-switch.
    public var requiresDictionaryMatchForAutoSwitch: Bool {
        switch self {
        case .searchOrURLField: return true
        case .normal, .launcher: return false
        }
    }

    public var label: String? {
        switch self {
        case .normal:
            return nil
        case .launcher(let appName, _):
            return "Launcher (\(appName))"
        case .searchOrURLField(let detail):
            return detail
        }
    }
}

/// Lightweight, zero-polling Accessibility inspector that detects when the user focuses
/// Spotlight, Raycast, Alfred, or a Search / Browser URL bar (`AXSearchField` / address field)
/// so Switcher can automatically switch to English while keeping bilingual search enabled in URL/search bars.
public struct FocusContextInspector: Sendable {
    /// Known macOS launcher & command-palette applications (many use non-activating overlay panels).
    public static let launcherBundleIDs: Set<String> = [
        "com.apple.Spotlight",
        "com.raycast.macos",
        "com.runningwithcrayons.Alfred",
        "com.runningwithcrayons.Alfred-3",
        "com.runningwithcrayons.Alfred-4",
        "com.runningwithcrayons.Alfred-5",
        "com.apple.launchpad.launcher",
        "com.apple.systemuiserver"
    ]

    /// Known macOS browser bundle identifiers (exact matches; supplemented by lowercased substring checks).
    public static let browserBundleIDs: Set<String> = [
        "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition",
        "org.mozilla.nightly",
        "app.zen-browser.zen",
        "org.mozilla.librewolf",
        "net.waterfox.waterfox",
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "com.google.Chrome.beta",
        "org.chromium.Chromium",
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi",
        "company.thebrowser.Browser",
        "company.thebrowser.dia",
        "com.operasoftware.Opera",
        "com.kagi.kagimacOS"
    ]

    private static let browserBundleSubstrings: [String] = [
        "firefox",
        "zen-browser",
        "librewolf",
        "waterfox",
        "google.chrome",
        "chromium",
        "apple.safari",
        "brave.browser",
        "microsoft.edgemac",
        "vivaldi",
        "thebrowser",
        "operasoftware",
        "kagimacos"
    ]

    private static let urlBarHints: [String] = [
        // English browser hints
        "address_and_search",
        "address and search",
        "enter website",
        "or enter address",
        "enter address",
        "enter url",
        "urlbar",
        "omnibox",
        "location bar",
        "smart search field",
        "search or enter",
        "search with ",
        // Russian localized browser hints
        "адресная строка",
        "поиск или ввод",
        "или введите адрес",
        "или адрес",
        "введите веб-адрес",
        "введите адрес",
        "умное поле поиска"
    ]

    private static let webSearchComboboxPrompts: Set<String> = [
        "search",
        "поиск",
        "найти",
        "найдётся всё",
        "найдется всё",
        "найдется все",
        "search google",
        "поиск в google",
        "введите запрос"
    ]

    public init() {}

    /// Recognizes major macOS web browsers by exact bundle ID or lowercased substring match.
    public static func isBrowser(bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        let lower = bundleID.lowercased()
        if browserBundleIDs.contains(where: { $0.lowercased() == lower }) {
            return true
        }
        return browserBundleSubstrings.contains(where: { lower.contains($0) })
    }

    /// Inspects the currently focused macOS UI element via `AXUIElementCreateSystemWide()`.
    /// Safe to run off `@MainActor` (e.g., on a background serial queue) with a strict 40 ms AX IPC timeout
    /// and early short-circuits so busy apps cannot stall Switcher.
    public func inspectFocusedContext() -> FocusedContextKind {
        guard AXIsProcessTrusted() else { return .normal }

        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.04)

        var focusedRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard err == .success, let focusedRef else {
            return .normal
        }

        let element = focusedRef as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.04)

        // 1. Check owning process of the focused element (catches non-activating overlays like Spotlight & Raycast!)
        // and short-circuit immediately with ZERO AX attribute IPCs if it's a launcher.
        var pid: pid_t = 0
        var ownerBundleID: String?
        var ownerName: String?
        if AXUIElementGetPid(element, &pid) == .success, pid > 0,
           let app = NSRunningApplication(processIdentifier: pid) {
            ownerBundleID = app.bundleIdentifier
            ownerName = app.localizedName
        }

        if let launcher = Self.matchLauncher(ownerBundleID: ownerBundleID, ownerAppName: ownerName) {
            return launcher
        }

        // 2. Short-circuit immediately on native macOS search fields (`AXSearchField`).
        let subrole = Self.stringAttribute(element, kAXSubroleAttribute as CFString)
        if subrole == "AXSearchField" {
            return .searchOrURLField(detail: "Search Field")
        }

        // 3. Only query extra hint attributes for single-line text fields / combo boxes.
        let role = Self.stringAttribute(element, kAXRoleAttribute as CFString)
        guard role == "AXTextField" || role == "AXComboBox" else {
            return .normal
        }

        let identifier = Self.stringAttribute(element, "AXIdentifier" as CFString)
        let domIdentifier = Self.stringAttribute(element, "AXDOMIdentifier" as CFString)
        let title = Self.stringAttribute(element, kAXTitleAttribute as CFString)
        let description = Self.stringAttribute(element, kAXDescriptionAttribute as CFString)
        let roleDescription = Self.stringAttribute(element, kAXRoleDescriptionAttribute as CFString)
        let placeholder = Self.stringAttribute(element, "AXPlaceholderValue" as CFString)
        let isInsideBrowserToolbar = Self.isBrowser(bundleID: ownerBundleID)
            ? Self.hasAncestorWithRole(element, targetRole: "AXToolbar", maxDepth: 3)
            : false

        return Self.classify(
            ownerBundleID: ownerBundleID,
            ownerAppName: ownerName,
            role: role,
            subrole: subrole,
            identifier: identifier,
            description: description,
            roleDescription: roleDescription,
            placeholder: placeholder,
            domIdentifier: domIdentifier,
            title: title,
            isInsideBrowserToolbar: isInsideBrowserToolbar
        )
    }

    private static func matchLauncher(
        ownerBundleID: String?,
        ownerAppName: String?
    ) -> FocusedContextKind? {
        guard let bundleID = ownerBundleID else { return nil }
        let lowerBundle = bundleID.lowercased()
        if launcherBundleIDs.contains(where: { $0.lowercased() == lowerBundle })
            || lowerBundle.contains("spotlight")
            || lowerBundle.contains("raycast")
            || lowerBundle.contains("alfred") {
            return .launcher(appName: ownerAppName ?? bundleID, bundleID: bundleID)
        }
        return nil
    }

    /// Pure classification logic (unit-testable without live AXUIElements).
    public static func classify(
        ownerBundleID: String?,
        ownerAppName: String?,
        role: String?,
        subrole: String?,
        identifier: String?,
        description: String?,
        roleDescription: String?,
        placeholder: String?,
        domIdentifier: String? = nil,
        title: String? = nil,
        isInsideBrowserToolbar: Bool = false
    ) -> FocusedContextKind {
        // 1. Launcher overlay (Spotlight, Raycast, Alfred).
        if let launcher = matchLauncher(ownerBundleID: ownerBundleID, ownerAppName: ownerAppName) {
            return launcher
        }

        // 2. Native macOS search field (`AXSearchField`).
        if subrole == "AXSearchField" {
            return .searchOrURLField(detail: "Search Field")
        }

        // 3. Browser URL / address bar, search fields & command-palette text fields.
        let isTextInput = (role == "AXTextField" || role == "AXComboBox")
        guard isTextInput else { return .normal }

        let browser = isBrowser(bundleID: ownerBundleID)
        let lowerDOM = domIdentifier?.lowercased() ?? ""

        let combinedHints = [identifier, domIdentifier, title, description, roleDescription, placeholder]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")

        if (isInsideBrowserToolbar && browser)
            || lowerDOM.contains("urlbar")
            || lowerDOM.contains("omnibox")
            || lowerDOM.contains("locationbar")
            || urlBarHints.contains(where: { combinedHints.contains($0) }) {
            return .searchOrURLField(detail: "URL Bar")
        }

        if combinedHints.contains("command palette") || combinedHints.contains("quick open") {
            return .searchOrURLField(detail: "Command Palette")
        }

        if lowerDOM == "searchbar" || lowerDOM == "search-input" {
            return .searchOrURLField(detail: "Search Field")
        }

        if role == "AXComboBox" && browser {
            let trimmedCandidates = [title, description, placeholder]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            if trimmedCandidates.contains(where: { webSearchComboboxPrompts.contains($0) }) {
                return .searchOrURLField(detail: "Search Field")
            }
        }

        return .normal
    }

    private static func hasAncestorWithRole(
        _ element: AXUIElement,
        targetRole: String,
        maxDepth: Int
    ) -> Bool {
        var current = element
        for _ in 0..<maxDepth {
            var parentRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRef)
            guard err == .success, let parentRef, CFGetTypeID(parentRef) == AXUIElementGetTypeID() else {
                return false
            }
            let parent = parentRef as! AXUIElement
            AXUIElementSetMessagingTimeout(parent, 0.03)
            if stringAttribute(parent, kAXRoleAttribute as CFString) == targetRole {
                return true
            }
            current = parent
        }
        return false
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard err == .success, let str = value as? String, !str.isEmpty else {
            return nil
        }
        return str
    }
}
