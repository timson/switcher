import Foundation
import Carbon
import CoreGraphics

/// Monitors global keyboard and mouse events via `CGEvent.tapCreate` (`kCGHeadInsertEventTap`),
/// enforces `IsSecureEventInputEnabled()`, detects configured manual layout-cycle hotkeys,
/// and maintains an ephemeral in-memory `WordBuffer`.
@MainActor
public final class GlobalKeyMonitor {
    public var cycleHotkey: CycleHotkeyPreset = .optionSpace {
        didSet {
            doubleTapDetector.reset()
            modifierTriggerDetector.reset()
        }
    }

    public var convertLastWordHotkey: ConvertLastWordHotkeyPreset = .commandShiftZ
    public var undoAutoSwitchHotkey: UndoAutoSwitchHotkeyPreset = .controlOptionZ
    public var directLanguageHotkeys: DirectLanguageHotkeyPreset = .disabled

    /// Optional custom recorded shortcuts taking precedence over preset dropdowns.
    public var customCycleShortcut: CustomShortcut?
    public var customConvertShortcut: CustomShortcut?
    public var customUndoShortcut: CustomShortcut?

    /// Temporarily suspends global hotkey firing while the user is recording a new shortcut in Preferences.
    public var isRecordingShortcut: Bool = false

    public var doubleTapIntervalMs: Double = 350 {
        didSet { doubleTapDetector.maxIntervalSeconds = doubleTapIntervalMs / 1000.0 }
    }

    /// When paused, keystroke buffering is suspended and the buffer stays cleared.
    /// Manual layout-cycling hotkeys remain responsive.
    public var isPaused: Bool = false {
        didSet {
            if isPaused {
                resetBuffer(reason: .paused)
            }
        }
    }

    /// Provides the currently active language for tagging committed word snapshots.
    public var activeLanguageProvider: (() -> SupportedLanguage?)?

    /// Fired when the configured global layout-cycle hotkey is triggered.
    public var onCycleHotkeyTriggered: (() -> Void)?

    /// Fired when a direct Left/Right modifier language key triggers (`true` = English, `false` = Secondary).
    public var onDirectLanguageHotkeyTriggered: ((Bool) -> Void)?

    /// Fired when printable typing starts (used to dismiss floating caret HUD cleanly).
    public var onTypingStarted: (() -> Void)?

    /// Fired when the manual "Convert Last Word" hotkey is triggered.
    /// Returns `true` if a word was converted (consuming the hotkey), or `false` to pass through.
    public var onConvertLastWordHotkey: (() -> Bool)?

    /// Fired when the dedicated "Undo Last Auto-Switch" hotkey is triggered.
    /// Returns `true` if an undo was performed (consuming the hotkey).
    public var onUndoAutoSwitchHotkey: (() -> Bool)?

    /// Fired when plain `Backspace` is pressed while the current word buffer is empty.
    /// Returns `true` to consume Backspace as a quick "Undo Last Auto-Switch" trigger.
    public var onImmediateBackspaceWhenEmpty: (() -> Bool)?

    /// Fired when a user mouse click, navigation key, shortcut, or non-Backspace keyDown invalidates
    /// quick-undo / last-word cursor alignment.
    public var onCursorContextInvalidated: ((WordBoundaryReason) -> Void)?

    /// Fired when a focus-changing action occurs (mouse click, Cmd+Space/L/K/F/T shortcut, or first key of a new word)
    /// so `AppController` can inspect Spotlight/Raycast/Alfred/`AXSearchField` context with zero polling.
    public var onFocusContextCheckNeeded: ((Bool) -> Void)?

    /// Fired whenever the in-memory word buffer changes (current word text, keycodes).
    public var onBufferUpdated: ((String, [UInt16]) -> Void)?

    /// Fired when a word is committed at a word boundary (Space, Enter, Tab, Punctuation, Escape).
    /// Return `true` to swallow/consume the boundary keystroke (e.g., so `RetroactiveCorrector`
    /// can replace the word and replay the boundary keystroke cleanly afterward).
    public var onWordCommitted: ((CommittedWord, BoundaryKeystroke) -> Bool)?

    /// Fired whenever macOS Secure Event Input state transitions (e.g., entering/leaving password fields).
    public var onSecureInputStateChanged: ((Bool) -> Void)?

    public private(set) var isRunning: Bool = false
    public private(set) var isSecureInputActive: Bool = false
    /// True while typing inside inline Markdown backticks (`` `...` ``), suspending auto-switch for code snippets.
    public private(set) var isInsideInlineCode: Bool = false
    public private(set) var lastError: String?

    /// Snapshot of the currently buffered in-progress keystrokes (used for mid-word manual conversion).
    public var currentBufferedEntries: [KeystrokeEntry] {
        wordBuffer.entries
    }

    nonisolated(unsafe) private var eventTap: CFMachPort?
    nonisolated(unsafe) private var runLoopSource: CFRunLoopSource?
    private var wordBuffer = WordBuffer()
    private var doubleTapDetector = DoubleTapShiftDetector()
    private var modifierTriggerDetector = ModifierTriggerDetector()

    public init() {}

    deinit {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
    }

    /// Starts the `CGEventTap` on the main run loop. Requires Accessibility permission.
    @discardableResult
    public func start() -> Bool {
        if isRunning {
            return true
        }

        let eventMask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: GlobalKeyMonitor.eventTapCallback,
            userInfo: userInfo
        ) else {
            lastError = "Unable to create CGEventTap. Verify Accessibility permission is granted."
            isRunning = false
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isRunning = true
        self.lastError = nil
        return true
    }

    /// Stops and tears down the `CGEventTap`.
    public func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
            self.eventTap = nil
        }
        isRunning = false
        resetBuffer(reason: .manualReset)
        doubleTapDetector.reset()
        modifierTriggerDetector.reset()
    }

    /// Clears the in-memory word buffer for external boundary events (app switch, layout change, etc.).
    public func resetBuffer(reason: WordBoundaryReason) {
        if reason != .space && reason != .tab && reason != .punctuation {
            isInsideInlineCode = false
        }
        let result = wordBuffer.reset(reason: reason)
        if case .discarded = result {
            onBufferUpdated?(wordBuffer.currentWord, wordBuffer.currentKeyCodes)
        }
    }

    // MARK: - CGEventTap C Callback

    /// Pure `Sendable` event payload extracted synchronously on the main run loop before entering `@MainActor`.
    private enum CapturedTapEvent: Sendable {
        case tapDisabled
        case syntheticSelfEvent
        case mouseDown
        case secureInput
        case flagsChanged(keyCode: UInt16, modifiers: KeyModifierFlags)
        case keyDown(keyCode: UInt16, modifiers: KeyModifierFlags, isAutoRepeat: Bool, character: String)
        case other
    }

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }

        // `GlobalKeyMonitor` is `@MainActor`-isolated (hence `Sendable`).
        let monitor = Unmanaged<GlobalKeyMonitor>.fromOpaque(userInfo).takeUnretainedValue()
        let captured = extractCapturedEvent(type: type, event: event)

        // The tap is installed on `CFRunLoopGetMain()`, so callbacks run synchronously on the main actor.
        let shouldConsume = MainActor.assumeIsolated {
            monitor.handleCapturedEvent(captured)
        }
        return shouldConsume ? nil : Unmanaged.passUnretained(event)
    }

    nonisolated private static func extractCapturedEvent(
        type: CGEventType,
        event: CGEvent
    ) -> CapturedTapEvent {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            return .tapDisabled
        }

        // Ignore synthetic keystrokes generated by `RetroactiveCorrector` to prevent feedback loops.
        if event.getIntegerValueField(.eventSourceUserData) == RetroactiveCorrector.syntheticEventMagicTag {
            return .syntheticSelfEvent
        }

        if type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown {
            return .mouseDown
        }

        // SECURITY REQUIREMENT: Strictly ignore all keyboard events when Secure Input is active
        // (password boxes, Keychain prompts, sudo). Never read, buffer, or log keystrokes.
        if IsSecureEventInputEnabled() {
            return .secureInput
        }

        switch type {
        case .flagsChanged:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let modifiers = convertModifiers(event.flags)
            return .flagsChanged(keyCode: keyCode, modifiers: modifiers)

        case .keyDown:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let modifiers = convertModifiers(event.flags)
            let isAutoRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let character = extractUnicodeString(from: event)
            return .keyDown(
                keyCode: keyCode,
                modifiers: modifiers,
                isAutoRepeat: isAutoRepeat,
                character: character
            )

        default:
            return .other
        }
    }

    /// - Returns: `true` if the event should be consumed/suppressed; `false` to pass it through.
    private func handleCapturedEvent(_ captured: CapturedTapEvent) -> Bool {
        switch captured {
        case .tapDisabled:
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return false

        case .syntheticSelfEvent:
            return false

        case .mouseDown:
            doubleTapDetector.reset()
            modifierTriggerDetector.reset()
            resetBuffer(reason: .mouseClick)
            onCursorContextInvalidated?(.mouseClick)
            onFocusContextCheckNeeded?(true)
            return false

        case .secureInput:
            if !isSecureInputActive {
                isSecureInputActive = true
                onSecureInputStateChanged?(true)
            }
            doubleTapDetector.reset()
            modifierTriggerDetector.reset()
            resetBuffer(reason: .secureInput)
            onCursorContextInvalidated?(.secureInput)
            return false

        case .flagsChanged(let keyCode, let modifiers):
            clearSecureInputFlagIfNeeded()
            handleFlagsChanged(keyCode: keyCode, modifiers: modifiers)
            return false

        case .keyDown(let keyCode, let modifiers, let isAutoRepeat, let character):
            clearSecureInputFlagIfNeeded()
            return handleKeyDown(
                keyCode: keyCode,
                modifiers: modifiers,
                isAutoRepeat: isAutoRepeat,
                character: character
            )

        case .other:
            return false
        }
    }

    private func clearSecureInputFlagIfNeeded() {
        if isSecureInputActive {
            isSecureInputActive = false
            onSecureInputStateChanged?(false)
        }
    }

    private func handleFlagsChanged(keyCode: UInt16, modifiers: KeyModifierFlags) {
        guard !isRecordingShortcut else { return }

        let timestamp = ProcessInfo.processInfo.systemUptime

        // 1. Double-Tap Shift cycle hotkey.
        if customCycleShortcut == nil && cycleHotkey == .doubleTapShift {
            let shiftPressed = modifiers.contains(.shift)
            let otherMods = modifiers.contains(.command) || modifiers.contains(.control) || modifiers.contains(.option)
            if doubleTapDetector.handleFlagsChanged(
                shiftPressed: shiftPressed,
                otherModifiersPressed: otherMods,
                timestamp: timestamp
            ) {
                resetBuffer(reason: .layoutSwitch)
                onCycleHotkeyTriggered?()
                return
            }
        }

        // 2. Modifier-only gestures: chords (⌃+⇧, ⌘+⇧, ⌥+⇧), single Right/Left ⌥ convert,
        // and direct Left/Right language modifier keys.
        guard let gesture = modifierTriggerDetector.handleFlagsChanged(
            keyCode: keyCode,
            modifiers: modifiers,
            timestamp: timestamp
        ) else {
            return
        }

        switch gesture {
        case .modifierChord(let chord):
            if customCycleShortcut == nil,
               let expectedChord = cycleHotkey.modifierOnlyChord,
               chord == expectedChord {
                resetBuffer(reason: .layoutSwitch)
                onCursorContextInvalidated?(.layoutSwitch)
                onCycleHotkeyTriggered?()
            }

        case .singleModifierTap(let side):
            // Check single-tap Right/Left Option for Convert Last Word.
            if customConvertShortcut == nil {
                if (convertLastWordHotkey == .singleRightOption && side == .rightOption)
                    || (convertLastWordHotkey == .singleLeftOption && side == .leftOption) {
                    _ = onConvertLastWordHotkey?()
                    return
                }
            }

            // Check direct Left/Right modifier keys (Left = EN, Right = Secondary).
            switch directLanguageHotkeys {
            case .leftRightCommand:
                if side == .leftCommand {
                    resetBuffer(reason: .layoutSwitch)
                    onDirectLanguageHotkeyTriggered?(true)
                } else if side == .rightCommand {
                    resetBuffer(reason: .layoutSwitch)
                    onDirectLanguageHotkeyTriggered?(false)
                }
            case .leftRightOption:
                if side == .leftOption {
                    resetBuffer(reason: .layoutSwitch)
                    onDirectLanguageHotkeyTriggered?(true)
                } else if side == .rightOption {
                    resetBuffer(reason: .layoutSwitch)
                    onDirectLanguageHotkeyTriggered?(false)
                }
            case .leftRightShift:
                if side == .leftShift {
                    resetBuffer(reason: .layoutSwitch)
                    onDirectLanguageHotkeyTriggered?(true)
                } else if side == .rightShift {
                    resetBuffer(reason: .layoutSwitch)
                    onDirectLanguageHotkeyTriggered?(false)
                }
            case .disabled:
                break
            }
        }
    }

    /// - Returns: `true` if the event should be consumed/swallowed (e.g., hotkeys or swallowed auto-correct boundary).
    private func handleKeyDown(
        keyCode: UInt16,
        modifiers: KeyModifierFlags,
        isAutoRepeat: Bool,
        character: String
    ) -> Bool {
        doubleTapDetector.handleNonModifierKeyDown()
        modifierTriggerDetector.handleOtherInput()

        // While recording a custom shortcut in Preferences, pass keys straight through to the recorder.
        if isRecordingShortcut {
            return false
        }

        // 1. Check manual layout-cycle hotkey (custom override takes precedence over preset).
        let matchesCycle = customCycleShortcut?.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
            ?? cycleHotkey.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
        if matchesCycle {
            if !isAutoRepeat {
                resetBuffer(reason: .layoutSwitch)
                onCursorContextInvalidated?(.layoutSwitch)
                onCycleHotkeyTriggered?()
            }
            return true
        }

        // 2. Check manual "Convert Last Word" hotkey (custom override takes precedence).
        let matchesConvert = customConvertShortcut?.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
            ?? convertLastWordHotkey.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
        if matchesConvert {
            if !isAutoRepeat {
                return onConvertLastWordHotkey?() ?? false
            }
            return true
        }

        // 3. Check dedicated "Undo Last Auto-Switch" hotkey (custom override takes precedence).
        let matchesUndo = customUndoShortcut?.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
            ?? undoAutoSwitchHotkey.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
        if matchesUndo {
            if !isAutoRepeat {
                return onUndoAutoSwitchHotkey?() ?? false
            }
            return true
        }

        // 4. Quick-Undo on immediate plain Backspace right after an auto-correction.
        let relevantMods = modifiers.intersection([.shift, .control, .option, .command])
        if keyCode == WordBuffer.KeyCode.backspace && relevantMods.isEmpty && wordBuffer.isEmpty && !isAutoRepeat {
            if onImmediateBackspaceWhenEmpty?() == true {
                return true
            }
        }

        // When paused, pass events straight through without buffering.
        guard !isPaused else {
            return false
        }

        // Track inline Markdown backticks (`...`) so code snippets in Slack/GitHub/Notion aren't auto-switched.
        if character == "`" {
            isInsideInlineCode.toggle()
        } else if keyCode == WordBuffer.KeyCode.returnKey || keyCode == WordBuffer.KeyCode.keypadEnter || keyCode == WordBuffer.KeyCode.escape {
            isInsideInlineCode = false
        }

        // Detect shortcuts that commonly open launchers or URL/search bars (Cmd+Space, Cmd+L, Cmd+K, Cmd+F, Cmd+T).
        if modifiers.contains(.command) && Self.focusTriggerShortcutKeyCodes.contains(keyCode) && !isAutoRepeat {
            onFocusContextCheckNeeded?(true)
        }

        let activeLang = activeLanguageProvider?()
        let result = wordBuffer.processKeyDown(
            keyCode: keyCode,
            modifiers: modifiers,
            character: character,
            activeLanguage: activeLang
        )

        switch result {
        case .appended:
            onTypingStarted?()
            onCursorContextInvalidated?(.manualReset)
            onBufferUpdated?(wordBuffer.currentWord, wordBuffer.currentKeyCodes)
            return false

        case .deletedLastCharacter:
            onBufferUpdated?(wordBuffer.currentWord, wordBuffer.currentKeyCodes)
            return false

        case .discarded(let reason):
            onCursorContextInvalidated?(reason)
            onBufferUpdated?(wordBuffer.currentWord, wordBuffer.currentKeyCodes)
            return false

        case .committed(let word):
            onBufferUpdated?(wordBuffer.currentWord, wordBuffer.currentKeyCodes)
            let boundary = BoundaryKeystroke(
                keyCode: keyCode,
                modifiers: modifiers,
                character: character,
                reason: word.reason
            )
            return onWordCommitted?(word, boundary) ?? false

        case .ignored:
            if keyCode == WordBuffer.KeyCode.space || keyCode == WordBuffer.KeyCode.returnKey || keyCode == WordBuffer.KeyCode.tab {
                onCursorContextInvalidated?(.space)
            }
            return false
        }
    }

    /// Keycodes for Cmd+Space (49), Cmd+L (37), Cmd+K (40), Cmd+F (3), Cmd+T (17) which open launchers or URL/search fields.
    private static let focusTriggerShortcutKeyCodes: Set<UInt16> = [49, 37, 40, 3, 17]

    nonisolated private static func convertModifiers(_ flags: CGEventFlags) -> KeyModifierFlags {
        var result: KeyModifierFlags = []
        if flags.contains(.maskShift) { result.insert(.shift) }
        if flags.contains(.maskControl) { result.insert(.control) }
        if flags.contains(.maskAlternate) { result.insert(.option) }
        if flags.contains(.maskCommand) { result.insert(.command) }
        if flags.contains(.maskAlphaShift) { result.insert(.capsLock) }
        return result
    }

    nonisolated private static func extractUnicodeString(from event: CGEvent) -> String {
        var actualLength: Int = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(
            maxStringLength: buffer.count,
            actualStringLength: &actualLength,
            unicodeString: &buffer
        )
        guard actualLength > 0 else { return "" }
        return String(utf16CodeUnits: buffer, count: actualLength)
    }
}
