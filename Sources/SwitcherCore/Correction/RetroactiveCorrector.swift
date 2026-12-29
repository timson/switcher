import Foundation

/// A previous edit may be undone only at the same caret in the same focused field.
@MainActor
public struct EditAnchor {
    fileprivate let editor: any FocusedTextEditor
    fileprivate let caret: Int
}

public enum CorrectionResult {
    case completed(EditAnchor)
    case cancelled
    case failed(String)
}

/// Native boundary events always pass through. For literal separators we wait for the
/// editor to insert them. For submission/navigation we only allow an inline AX edit.
/// No operation synthesizes Backspace, Return or Tab.
@MainActor
public final class RetroactiveCorrector {
    public nonisolated static let syntheticEventMagicTag: Int64 = 0x5357_4954_4348_4552
    public typealias Completion = @MainActor (CorrectionResult) -> Void

    private let focusedEditor: () -> (any FocusedTextEditor)?
    private let now: () -> ContinuousClock.Instant
    private var operation: Task<Void, Never>?
    private var completion: Completion?
    private var generation: UInt64 = 0
    private var restoreSelection: (() -> Void)?
    public var isInjecting: Bool { completion != nil }

    public convenience init() { self.init(focusedEditor: { AccessibilityEditor() }) }

    public init(
        now: @escaping () -> ContinuousClock.Instant = { .now },
        focusedEditor: @escaping () -> (any FocusedTextEditor)?
    ) {
        self.now = now
        self.focusedEditor = focusedEditor
    }

    public func readSelection() -> (text: String, anchor: EditAnchor)? {
        guard let editor = focusedEditor(), editor.isFocused,
              let selection = editor.selection, (1...2400).contains(selection.length),
              let text = editor.text(in: selection), editor.isFocused,
              editor.selection == selection else { return nil }
        return (text, EditAnchor(editor: editor, caret: selection.location))
    }

    public func readSelectedTextViaAccessibility() -> String? { readSelection()?.text }

    /// Called before processing a new physical input or focus change.
    public func cancel() {
        guard isInjecting else { return }
        operation?.cancel()
        finish(.cancelled)
    }

    private func finish(_ result: CorrectionResult) {
        let callback = completion
        generation &+= 1
        operation = nil
        completion = nil
        let restore = restoreSelection
        restoreSelection = nil
        switch result {
        case .cancelled, .failed: restore?()
        case .completed: break
        }
        callback?(result)
    }

    /// Returns whether the request was accepted. The completion reports actual delivery.
    /// For manual edits, expectedText must include any already inserted separator.
    @discardableResult
    public func replaceText(
        expectedText: String,
        replacementText: String,
        selection: Bool = false,
        anchor: EditAnchor? = nil,
        nativeBoundary: BoundaryKeystroke? = nil,
        method: TextInjectionMethod,
        switchLayout: @escaping @MainActor () -> Bool,
        onComplete: @escaping Completion
    ) -> Bool {
        let inlineDeadline = now() + .milliseconds(50)
        let suffix = nativeBoundary?.literalSuffix ?? ""
        guard !isInjecting, !expectedText.isEmpty, !replacementText.isEmpty,
              let editor = anchor?.editor ?? focusedEditor(), editor.isFocused,
              let range = editor.selection, range.location >= 0, range.location != NSNotFound,
              anchor == nil || anchor?.caret == range.location,
              selection ? range.length == expectedText.utf16.count : (range.length == 0 || !suffix.isEmpty) else {
            onComplete(.cancelled)
            return false
        }

        let actionKey = nativeBoundary != nil && suffix.isEmpty
        guard !actionKey || (nativeBoundary?.reason == .newline || nativeBoundary?.reason == .tab) else {
            onComplete(.cancelled)
            return false
        }
        let expected = expectedText + suffix
        let replacement = replacementText + suffix
        let start = selection ? range.location : range.location - expectedText.utf16.count
        guard start >= 0, start <= Int.max - expected.utf16.count, range.location <= Int.max - suffix.utf16.count,
              start <= Int.max - replacement.utf16.count else {
            onComplete(.cancelled)
            return false
        }
        // The native separator replaces any highlighted browser autocomplete
        // suffix. Require the resulting caret to collapse before touching text.
        let original = NSRange(location: range.location + suffix.utf16.count, length: selection ? range.length : 0)
        let target = NSRange(location: start, length: expected.utf16.count)
        let updated = NSRange(location: start, length: replacement.utf16.count)
        let revision = generation
        completion = onComplete

        func verify() -> Bool {
            guard generation == revision, editor.isFocused else { return false }
            let caret = NSRange(location: NSMaxRange(updated), length: 0)
            let current = editor.selection
            guard current == updated || current == caret,
                  editor.text(in: updated)?.utf16.elementsEqual(replacement.utf16) == true else { return false }
            if current == updated {
                guard editor.select(caret), editor.selection == caret else { return false }
            }
            guard editor.isFocused, generation == revision else { return false }
            guard switchLayout() else {
                finish(.failed("Text changed, but the keyboard layout could not be switched. Check Input Sources."))
                return true
            }
            finish(.completed(EditAnchor(editor: editor, caret: caret.location)))
            return true
        }

        func apply() -> Bool {
            guard generation == revision else { return false }
            // Limit synchronous AX work. Time spent yielding for the native separator
            // does not count against the input callback's budget.
            let deadline = suffix.isEmpty ? inlineDeadline : now() + .milliseconds(50)
            guard editor.isFocused, editor.selection == original,
                  editor.text(in: target)?.utf16.elementsEqual(expected.utf16) == true,
                  now() < deadline else {
                finish(.cancelled)
                return false
            }
            if target != original {
                restoreSelection = {
                    guard editor.isFocused, editor.selection == target,
                          editor.text(in: target)?.utf16.elementsEqual(expected.utf16) == true else { return }
                    _ = editor.select(original)
                }
                guard editor.select(target) else {
                    finish(.cancelled)
                    return false
                }
            }
            guard editor.isFocused, editor.selection == target,
                  editor.text(in: target)?.utf16.elementsEqual(expected.utf16) == true,
                  generation == revision, now() < deadline else {
                finish(.cancelled)
                return false
            }
            // Never leave a selection we created waiting for an asynchronous key event.
            // A physical key could overwrite that selection before the event is delivered.
            let userSelection = selection && nativeBoundary == nil && target == original
            switch editor.replaceSelection(with: replacement, method: method, allowEvents: userSelection) {
            case .unavailable:
                finish(.failed("This field does not support direct replacement. Select the text and use Convert Selection."))
                return false
            case .uncertain:
                finish(.failed("The editor did not confirm the write. Check the text before continuing."))
            case .applied:
                if !verify() && generation == revision {
                    finish(.failed("Could not verify the edit. Check the text before continuing."))
                }
            case .posted:
                // A posted event is not evidence that the editor accepted the text.
                operation = Task { @MainActor [weak self] in
                    for _ in 0..<10 {
                        try? await Task.sleep(for: .milliseconds(8))
                        guard let self, self.generation == revision else { return }
                        if !editor.isFocused {
                            self.finish(.cancelled)
                            return
                        }
                        if verify() { return }
                    }
                    guard let self, self.generation == revision else { return }
                    self.finish(.failed("Could not confirm insertion. Check the text before continuing."))
                }
            }
            return true
        }

        if suffix.isEmpty { return apply() }
        operation = Task { @MainActor [weak self] in
            // Browser accessibility trees can lag behind the native Space.
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(4))
                guard let self, self.generation == revision else { return }
                guard editor.isFocused else { self.finish(.cancelled); return }
                let current = editor.selection
                if current == original { break }
                if let current, current != range { self.finish(.cancelled); return }
            }
            _ = apply()
        }
        return true
    }
}
