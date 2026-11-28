import Foundation
import AppKit
import ApplicationServices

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
/// so Switcher can automatically switch to English and suspend auto-switching.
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

    public init() {}

    /// Inspects the currently focused macOS UI element via `AXUIElementCreateSystemWide()`.
    /// Safe and fast (< 0.3 ms); returns `.normal` if Accessibility isn't granted or unavailable.
    @MainActor
    public func inspectFocusedContext() -> FocusedContextKind {
        guard AXIsProcessTrusted() else { return .normal }

        let systemWide = AXUIElementCreateSystemWide()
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

        // 1. Check owning process of the focused element (catches non-activating overlays like Spotlight & Raycast!).
        var pid: pid_t = 0
        var ownerBundleID: String?
        var ownerName: String?
        if AXUIElementGetPid(element, &pid) == .success, pid > 0,
           let app = NSRunningApplication(processIdentifier: pid) {
            ownerBundleID = app.bundleIdentifier
            ownerName = app.localizedName
        }

        // 2. Read Accessibility role/subrole/identifier/description attributes.
        let role = Self.stringAttribute(element, kAXRoleAttribute as CFString)
        let subrole = Self.stringAttribute(element, kAXSubroleAttribute as CFString)
        let identifier = Self.stringAttribute(element, "AXIdentifier" as CFString)
        let description = Self.stringAttribute(element, kAXDescriptionAttribute as CFString)
        let roleDescription = Self.stringAttribute(element, kAXRoleDescriptionAttribute as CFString)
        let placeholder = Self.stringAttribute(element, "AXPlaceholderValue" as CFString)

        return Self.classify(
            ownerBundleID: ownerBundleID,
            ownerAppName: ownerName,
            role: role,
            subrole: subrole,
            identifier: identifier,
            description: description,
            roleDescription: roleDescription,
            placeholder: placeholder
        )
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
        placeholder: String?
    ) -> FocusedContextKind {
        // 1. Launcher overlay (Spotlight, Raycast, Alfred).
        if let bundleID = ownerBundleID {
            let lowerBundle = bundleID.lowercased()
            if launcherBundleIDs.contains(where: { $0.lowercased() == lowerBundle })
                || lowerBundle.contains("spotlight")
                || lowerBundle.contains("raycast")
                || lowerBundle.contains("alfred") {
                return .launcher(appName: ownerAppName ?? bundleID, bundleID: bundleID)
            }
        }

        // 2. Native macOS search field (`AXSearchField`).
        if subrole == "AXSearchField" {
            return .searchOrURLField(detail: "Search Field")
        }

        // 3. Browser URL / address bar & command-palette text fields.
        let isTextInput = (role == "AXTextField" || role == "AXComboBox")
        guard isTextInput else { return .normal }

        let combinedHints = [identifier, description, roleDescription, placeholder]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")

        if combinedHints.contains("address_and_search")
            || combinedHints.contains("address and search")
            || combinedHints.contains("enter website")
            || combinedHints.contains("urlbar")
            || combinedHints.contains("omnibox")
            || combinedHints.contains("location bar")
            || combinedHints.contains("smart search field")
            || combinedHints.contains("search or enter") {
            return .searchOrURLField(detail: "URL Bar")
        }

        if combinedHints.contains("command palette") || combinedHints.contains("quick open") {
            return .searchOrURLField(detail: "Command Palette")
        }

        return .normal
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
