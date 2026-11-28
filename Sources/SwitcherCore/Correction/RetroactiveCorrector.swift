import Foundation
import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

/// Performs Phase 3 retroactive text replacement by erasing `deleteCount` characters
/// via synthetic Backspaces, switching the active macOS input source, injecting the
/// converted text (via direct Unicode `CGEvent`s or clipboard-preserving paste), and
/// optionally replaying a swallowed boundary keystroke (`Space`, `Return`, `Tab`, punctuation).
///
/// Every synthetic `CGEvent` is created from a `.privateState` event source (preventing
/// physical held modifiers like `Cmd+Shift` from bleeding into Backspace/text events) and
/// stamped with `syntheticEventMagicTag` so `GlobalKeyMonitor` ignores its own events.
@MainActor
public final class RetroactiveCorrector {
    /// Magic 64-bit tag ("SWITCHER" in ASCII) written to `CGEventField.eventSourceUserData`
    /// so `GlobalKeyMonitor` strictly ignores synthetic events injected by Switcher.
    public nonisolated static let syntheticEventMagicTag: Int64 = 0x5357_4954_4348_4552

    public private(set) var isInjecting: Bool = false

    public init() {}

    /// Reads currently highlighted text in the focused macOS UI element using the Accessibility API
    /// (zero clipboard disruption). Returns `nil` if nothing is selected or secure input is active.
    public func readSelectedTextViaAccessibility() -> String? {
        guard !IsSecureEventInputEnabled() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let focusErr = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        )
        guard focusErr == .success, let focusedRef else { return nil }

        // Safe CoreFoundation toll-free cast (`AXUIElement` is a CFTypeRef).
        let focusedElement = focusedRef as! AXUIElement
        var selectedRef: CFTypeRef?
        let selErr = AXUIElementCopyAttributeValue(
            focusedElement,
            kAXSelectedTextAttribute as CFString,
            &selectedRef
        )
        guard selErr == .success, let selected = selectedRef as? String, !selected.isEmpty else {
            return nil
        }
        return selected
    }

    /// Replaces the currently highlighted text selection (without sending Backspaces — typing/pasting
    /// replaces the selection atomically) and switches the active keyboard layout.
    public func replaceSelection(
        with replacementText: String,
        targetLanguage: SupportedLanguage?,
        preferredSourceID: String?,
        method: TextInjectionMethod,
        inputSources: InputSourceManager,
        onComplete: (@MainActor (Bool) -> Void)? = nil
    ) {
        replaceText(
            deleteCount: 0,
            replacementText: replacementText,
            targetLanguage: targetLanguage,
            preferredSourceID: preferredSourceID,
            replayBoundary: nil,
            method: method,
            inputSources: inputSources,
            onComplete: onComplete
        )
    }

    /// Executes retroactive word replacement asynchronously so `CGEventTap` never blocks.
    public func replaceText(
        deleteCount: Int,
        replacementText: String,
        targetLanguage: SupportedLanguage?,
        preferredSourceID: String?,
        replayBoundary: BoundaryKeystroke?,
        method: TextInjectionMethod,
        inputSources: InputSourceManager,
        onComplete: (@MainActor (Bool) -> Void)? = nil
    ) {
        // Strictly refuse to inject anything into secure input fields (password boxes).
        guard !IsSecureEventInputEnabled() else {
            onComplete?(false)
            return
        }
        guard !isInjecting else {
            onComplete?(false)
            return
        }

        isInjecting = true

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isInjecting = false }

            // Re-verify Secure Input right before posting events.
            guard !IsSecureEventInputEnabled() else {
                onComplete?(false)
                return
            }

            // 1. Delete the mistyped characters using clean synthetic Backspace events.
            if deleteCount > 0 {
                await Self.postBackspaces(count: deleteCount)
            }

            // 2. Switch the active macOS input source so subsequent typing matches.
            if let targetLanguage {
                _ = inputSources.selectLanguage(targetLanguage, preferredSourceID: preferredSourceID)
            }

            // Brief settle delay so target app finishes processing Backspaces and TIS updates.
            try? await Task.sleep(nanoseconds: 15_000_000) // 15 ms

            guard !IsSecureEventInputEnabled() else {
                onComplete?(false)
                return
            }

            // 3. Inject converted text.
            if !replacementText.isEmpty {
                switch method {
                case .unicodeEvents:
                    await Self.postUnicodeString(replacementText)
                case .clipboardPaste:
                    await Self.pasteViaPreservedClipboard(replacementText)
                }
            }

            // 4. Replay the swallowed word-boundary keystroke (Space / Return / Tab / punctuation).
            if let boundary = replayBoundary {
                try? await Task.sleep(nanoseconds: 8_000_000) // 8 ms
                Self.postBoundaryKeystroke(boundary)
            }

            onComplete?(true)
        }
    }

    // MARK: - Synthetic CGEvent Posting

    private static func makePrivateSource() -> CGEventSource? {
        CGEventSource(stateID: .privateState)
    }

    private static func tagAndPost(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMagicTag)
        event.post(tap: .cghidEventTap)
    }

    private static func postBackspaces(count: Int) async {
        guard count > 0 else { return }
        let source = makePrivateSource()
        let backspaceCode = CGKeyCode(kVK_Delete)

        for _ in 0..<count {
            if let down = CGEvent(keyboardEventSource: source, virtualKey: backspaceCode, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: backspaceCode, keyDown: false) {
                down.flags = []
                up.flags = []
                tagAndPost(down)
                tagAndPost(up)
            }
            try? await Task.sleep(nanoseconds: 2_500_000) // 2.5 ms pacing
        }
    }

    private static func postUnicodeString(_ text: String) async {
        let source = makePrivateSource()

        for scalarCluster in text {
            var utf16 = Array(String(scalarCluster).utf16)
            guard !utf16.isEmpty else { continue }

            if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
                down.flags = []
                up.flags = []
                down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
                up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
                tagAndPost(down)
                tagAndPost(up)
            }
            try? await Task.sleep(nanoseconds: 2_500_000) // 2.5 ms pacing
        }
    }

    /// Clipboard-preserving paste fallback for apps that ignore synthetic Unicode CGEvents.
    private static func pasteViaPreservedClipboard(_ text: String) async {
        let pasteboard = NSPasteboard.general
        let savedItems: [[NSPasteboard.PasteboardType: Data]] = (pasteboard.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict
        }
        let changeCountBefore = pasteboard.changeCount

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        let source = makePrivateSource()
        let vKeyCode = CGKeyCode(kVK_ANSI_V)
        if let down = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
           let up = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) {
            down.flags = .maskCommand
            up.flags = .maskCommand
            tagAndPost(down)
            tagAndPost(up)
        }

        // Give target app time to read pasteboard before restoring original contents.
        try? await Task.sleep(nanoseconds: 90_000_000) // 90 ms

        // Only restore if nothing else overwrote the pasteboard in the meantime.
        if pasteboard.changeCount == changeCountBefore + 1 {
            pasteboard.clearContents()
            let restoredItems: [NSPasteboardItem] = savedItems.compactMap { dict in
                guard !dict.isEmpty else { return nil }
                let item = NSPasteboardItem()
                for (type, data) in dict {
                    item.setData(data, forType: type)
                }
                return item
            }
            if !restoredItems.isEmpty {
                pasteboard.writeObjects(restoredItems)
            }
        }
    }

    private static func postBoundaryKeystroke(_ boundary: BoundaryKeystroke) {
        let source = makePrivateSource()

        switch boundary.reason {
        case .space, .newline, .tab:
            let code = CGKeyCode(boundary.keyCode)
            if let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) {
                down.flags = []
                up.flags = []
                tagAndPost(down)
                tagAndPost(up)
            }

        case .punctuation:
            var utf16 = Array(boundary.character.utf16)
            guard !utf16.isEmpty else { return }
            if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
                down.flags = []
                up.flags = []
                down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
                up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
                tagAndPost(down)
                tagAndPost(up)
            }

        default:
            break
        }
    }
}
