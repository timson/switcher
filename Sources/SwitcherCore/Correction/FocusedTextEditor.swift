import AppKit
import ApplicationServices
import Carbon

/// All offsets are UTF-16 offsets, as required by AXSelectedTextRange.
@MainActor
public protocol FocusedTextEditor: AnyObject {
    var isFocused: Bool { get }
    var selection: NSRange? { get }
    func text(in range: NSRange) -> String?
    func select(_ range: NSRange) -> Bool
    func replaceSelection(with text: String, method: TextInjectionMethod, allowEvents: Bool) -> EditDelivery
}

public enum EditDelivery {
    case applied, posted, unavailable, uncertain
}

/// Keeps a reference to the specific field. Never reads the full document or sends a
/// sequence of global delete events. Unsupported fields are left alone.
@MainActor
final class AccessibilityEditor: FocusedTextEditor {
    private let field: AXUIElement
    private let pid: pid_t
    private static var pasteInProgress = false

    init?() {
        guard let field = Self.focusedField() else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(field, &pid) == .success, pid > 0,
              pid == NSWorkspace.shared.frontmostApplication?.processIdentifier,
              !AppExclusionManager.isProtectedPasswordManager(
                bundleIdentifier: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
              ) else { return nil }
        self.field = field
        self.pid = pid
        guard attribute(kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole else { return nil }
    }

    /// Some terminal and Chromium views expose only their window, or no AX
    /// element. Never treat an explicit mismatch or secure field as missing AX.
    static func inlineField(pid: pid_t, word: String) -> InlineWordEdit.Field {
        guard !IsSecureEventInputEnabled() else { return .blocked }
        guard let element = focusedField() else { return .opaque }
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid else { return .blocked }
        let editor = AccessibilityEditor(field: element, pid: pid)
        guard editor.attribute(kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole else { return .blocked }
        guard let range = editor.selection else { return .opaque }
        guard range.length == 0, range.location >= word.utf16.count else { return .blocked }
        let typed = NSRange(location: range.location - word.utf16.count, length: word.utf16.count)
        guard let actual = editor.text(in: typed) else { return .opaque }
        return actual.utf16.elementsEqual(word.utf16) ? .editable : .blocked
    }

    private init(field: AXUIElement, pid: pid_t) {
        self.field = field
        self.pid = pid
    }

    private static func focusedField() -> AXUIElement? {
        guard !IsSecureEventInputEnabled() else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.04)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.025)
        return element
    }

    var isFocused: Bool {
        guard !IsSecureEventInputEnabled(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let current = Self.focusedField(), CFEqual(current, field) else { return false }
        return attribute(kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole
    }

    private func attribute(_ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field, key as CFString, &value) == .success else { return nil }
        return value
    }

    var selection: NSRange? {
        guard let value = attribute(kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range),
              range.location >= 0, range.length >= 0,
              range.location <= Int.max - range.length else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    private func axRange(_ range: NSRange) -> AXValue? {
        var value = CFRange(location: range.location, length: range.length)
        return AXValueCreate(.cfRange, &value)
    }

    func text(in range: NSRange) -> String? {
        guard !IsSecureEventInputEnabled(), let parameter = axRange(range) else { return nil }
        var value: CFTypeRef?
        if AXUIElementCopyParameterizedAttributeValue(
            field, kAXStringForRangeParameterizedAttribute as CFString, parameter, &value
        ) == .success, let string = value as? String {
            return string
        }
        guard selection == range else { return nil }
        return attribute(kAXSelectedTextAttribute) as? String
    }

    func select(_ range: NSRange) -> Bool {
        guard !IsSecureEventInputEnabled(), let value = axRange(range) else { return false }
        return AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }

    func replaceSelection(with text: String, method: TextInjectionMethod, allowEvents: Bool) -> EditDelivery {
        guard !IsSecureEventInputEnabled(), let original = selection else { return .unavailable }
        var writable = DarwinBoolean(false)
        let key = kAXSelectedTextAttribute as CFString
        if (method == .unicodeEvents || !allowEvents),
           AXUIElementIsAttributeSettable(field, key, &writable) == .success, writable.boolValue {
            // Never retry a possibly applied write via a second mechanism.
            guard isFocused, selection == original else { return .unavailable }
            switch AXUIElementSetAttributeValue(field, key, text as CFString) {
            case .success: return .applied
            case .cannotComplete: return .uncertain
            default: return .unavailable
            }
        }
        guard allowEvents, let source = CGEventSource(stateID: .privateState) else { return .unavailable }
        let isPaste = method == .clipboardPaste
        let code = CGKeyCode(isPaste ? kVK_ANSI_V : kVK_ANSI_A)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else {
            return .unavailable
        }
        var pasteRevision: Int?
        if isPaste {
            guard let revision = Self.preparePaste(text) else { return .unavailable }
            pasteRevision = revision
        } else {
            // A single Unicode event replaces the selection without interleaving characters.
            guard down.setVerifiedKeyboardText(text), up.setVerifiedKeyboardText(text) else { return .unavailable }
        }
        guard isFocused, selection == original else { return .unavailable }
        if let pasteRevision, NSPasteboard.general.changeCount != pasteRevision { return .unavailable }
        for event in [down, up] {
            event.flags = isPaste ? .maskCommand : []
            event.setIntegerValueField(.eventSourceUserData, value: RetroactiveCorrector.syntheticEventMagicTag)
            event.postToPid(pid)
        }
        return .posted
    }

    private static func preparePaste(_ text: String) -> Int? {
        // A second paste must never snapshot the temporary contents of the first.
        guard !pasteInProgress else { return nil }
        let board = NSPasteboard.general
        let original = board.changeCount
        var saved: [NSPasteboardItem] = []
        for item in board.pasteboardItems ?? [] {
            let copy = NSPasteboardItem()
            for type in item.types {
                guard let data = item.data(forType: type), copy.setData(data, forType: type) else { return nil }
            }
            saved.append(copy)
        }
        guard board.changeCount == original, !IsSecureEventInputEnabled() else { return nil }
        pasteInProgress = true
        board.clearContents()
        let written = board.setString(text, forType: .string)
        let owned = board.changeCount
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            defer { pasteInProgress = false }
            guard board.changeCount == owned else { return }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
        return written ? owned : nil
    }
}
