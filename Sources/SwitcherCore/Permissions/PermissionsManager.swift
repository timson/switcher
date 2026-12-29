import Foundation
import ApplicationServices
import AppKit

/// Tracks and requests macOS Accessibility permission required for `CGEventTap`.
@MainActor
public final class PermissionsManager: ObservableObject {
    @Published public private(set) var isAccessibilityGranted: Bool = false

    /// Called once Accessibility transitions from not-granted to granted.
    public var onPermissionGranted: (() -> Void)?

    nonisolated(unsafe) private var pollTimer: Timer?

    public init(monitor: Bool = true) {
        guard monitor else { return }
        self.isAccessibilityGranted = AXIsProcessTrusted()
        if !isAccessibilityGranted {
            startPollingUntilGranted()
        }
    }

    deinit {
        pollTimer?.invalidate()
    }

    /// Re-checks Accessibility status without prompting the user.
    @discardableResult
    public func refreshStatus() -> Bool {
        let trusted = AXIsProcessTrusted()
        let wasGranted = isAccessibilityGranted
        isAccessibilityGranted = trusted

        if trusted {
            stopPolling()
            if !wasGranted {
                onPermissionGranted?()
            }
        } else if pollTimer == nil {
            startPollingUntilGranted()
        }

        return trusted
    }

    /// Checks Accessibility status and displays the native macOS Accessibility prompt if not granted.
    @discardableResult
    public func requestAccessibilityPrompt() -> Bool {
        // Equivalent to kAXTrustedCheckOptionPrompt; avoids Swift 6 global C var concurrency diagnostic.
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: kCFBooleanTrue as Any] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)

        let wasGranted = isAccessibilityGranted
        isAccessibilityGranted = trusted

        if trusted {
            stopPolling()
            if !wasGranted {
                onPermissionGranted?()
            }
        } else {
            startPollingUntilGranted()
        }

        return trusted
    }

    /// Opens System Settings directly to Privacy & Security -> Accessibility.
    public func openSystemSettingsAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        startPollingUntilGranted()
    }

    private func startPollingUntilGranted() {
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshStatus()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
