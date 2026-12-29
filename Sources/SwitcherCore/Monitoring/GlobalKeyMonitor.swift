import Foundation
import AppKit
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
    public var isRecordingShortcut: Bool = false {
        didSet {
            if isRecordingShortcut && !oldValue { interruptMonitoring(reason: .shortcut) }
        }
    }

    /// Protected apps allow manual layout controls, but never conversion, undo, or text capture.
    public var isProtectedApp: Bool = false {
        didSet {
            if oldValue != isProtectedApp { refreshProtectedContext() }
        }
    }

    /// Check current focus before reading Unicode, even if app activation delivery is pending.
    public var isProtectedAppProvider: (() -> Bool)?

    /// Interrupt pending injection before new physical input or loss of event continuity.
    public var onPhysicalInput: (() -> Void)?

    public var doubleTapIntervalMs: Double = 350 {
        didSet { doubleTapDetector.maxIntervalSeconds = doubleTapIntervalMs / 1000.0 }
    }

    /// When paused, keystroke buffering is suspended and the buffer stays cleared.
    /// Manual layout-cycling hotkeys remain responsive.
    public var isPaused: Bool = false {
        didSet {
            if isPaused && !oldValue {
                interruptMonitoring(reason: .paused)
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

    /// Fired when a focus-changing action occurs (mouse click or Cmd+Space/L/K/F/T/E shortcut)
    /// so `AppController` can inspect Spotlight/Raycast/Alfred/`AXSearchField`/URL bar context with zero polling.
    public var onFocusContextCheckNeeded: ((FocusCheckTrigger) -> Void)?

    /// When `true`, keystroke updates materialize `currentWord` / `currentKeyCodes` and invoke `onBufferUpdated`.
    /// Keep `false` during normal typing so per-keystroke diagnostics allocations are skipped.
    public var isBufferDiagnosticsActive: Bool = false

    /// Fired whenever the in-memory word buffer changes (current word text, keycodes) while `isBufferDiagnosticsActive` is true.
    public var onBufferUpdated: ((String, [UInt16]) -> Void)?

    /// The callback can consume a boundary. Switcher always passes native boundaries through
    /// so the host receives the original event and modifiers exactly once.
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

    /// Snapshot of the current word string and keycodes (used to populate diagnostics when the popover opens).
    public var currentWordSnapshot: (word: String, keyCodes: [UInt16]) {
        (wordBuffer.currentWord, wordBuffer.currentKeyCodes)
    }

    nonisolated(unsafe) private var eventTap: CFMachPort?
    nonisolated(unsafe) private var runLoopSource: CFRunLoopSource?
    nonisolated(unsafe) private var globalMouseMonitor: Any?
    nonisolated(unsafe) private var localMouseMonitor: Any?
    private var wordBuffer = WordBuffer()
    private var wordOwner: pid_t?
    // Only printable keys from the current word. Hardware state queried later
    // can already reflect releases queued *after* the Space being processed.
    private(set) var heldWordKeys: Set<UInt16> = []
    private var tapProxy: CGEventTapProxy?
    public var usesGravePrefix = false
    private var awaitingPrefixKey = false
    private var protectedContextActive = false
    private var doubleTapDetector = DoubleTapShiftDetector()
    private var modifierTriggerDetector = ModifierTriggerDetector()

    public init() {}

    deinit {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
    }

    /// Starts the keyboard-only `CGEventTap` on the main run loop and passive AppKit mouse monitors.
    /// Requires Accessibility permission.
    @discardableResult
    public func start() -> Bool {
        if isRunning {
            return true
        }

        // Only intercept keyboard events in the active `.defaultTap` so macOS mouse clicks never wait on Switcher.
        let eventMask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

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
        installPassiveMouseMonitors()
        self.isRunning = true
        self.lastError = nil
        return true
    }

    /// Stops and tears down the `CGEventTap` and passive mouse monitors.
    public func stop() {
        removePassiveMouseMonitors()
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
        interruptMonitoring(reason: .navigation)
    }

    /// Clears the in-memory word buffer for external boundary events (app switch, layout change, etc.).
    public func resetBuffer(reason: WordBoundaryReason) {
        if reason != .space && reason != .tab && reason != .punctuation {
            isInsideInlineCode = false
        }
        clearWordTracking()
        awaitingPrefixKey = false
        let result = wordBuffer.reset(reason: reason)
        if case .discarded = result {
            emitBufferUpdateIfNeeded()
        }
        // Undo and the previous-word snapshot can outlive an empty buffer.
        onCursorContextInvalidated?(reason)
    }

    private func interruptMonitoring(reason: WordBoundaryReason) {
        onPhysicalInput?()
        doubleTapDetector.reset()
        modifierTriggerDetector.reset()
        resetBuffer(reason: reason)
    }

    private func clearWordTracking() {
        wordOwner = nil
        heldWordKeys.removeAll(keepingCapacity: true)
    }

    private func refreshProtectedContext() {
        let protected = isProtectedApp || isProtectedAppProvider?() == true
        guard protected != protectedContextActive else { return }
        protectedContextActive = protected
        doubleTapDetector.reset()
        modifierTriggerDetector.reset()
        if protected { resetBuffer(reason: .secureInput) }
    }

    private func emitBufferUpdateIfNeeded() {
        guard isBufferDiagnosticsActive, let onBufferUpdated else { return }
        onBufferUpdated(wordBuffer.currentWord, wordBuffer.currentKeyCodes)
    }

    private func installPassiveMouseMonitors() {
        removePassiveMouseMonitors()

        let mouseMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseMask) { [weak self] _ in
            guard let self else { return }
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self.handleMouseDown()
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.handleMouseDown()
                }
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseMask) { [weak self] event in
            // Clicking a menu item should not destroy its undo target. Actual edits
            // still revalidate the frontmost field and exact text before writing.
            MainActor.assumeIsolated {
                if NSApp.isActive { self?.handleMouseDown() }
                else { self?.onPhysicalInput?() }
            }
            return event
        }
    }

    private func removePassiveMouseMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    func handleMouseDown() {
        interruptMonitoring(reason: .mouseClick)
        onFocusContextCheckNeeded?(.mouseClick)
    }

    // MARK: - CGEventTap C Callback

    /// Pure `Sendable` event payload extracted synchronously on the main run loop.
    private enum CapturedTapEvent: Sendable {
        case tapDisabled
        case syntheticSelfEvent
        case secureInput
        case flagsChanged(keyCode: UInt16, modifiers: KeyModifierFlags)
        case keyDown(keyCode: UInt16, modifiers: KeyModifierFlags, isAutoRepeat: Bool, character: String?)
        case keyUp(keyCode: UInt16)
        case other
    }

    private static let eventTapCallback: CGEventTapCallBack = { proxy, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }

        // `GlobalKeyMonitor` is `@MainActor`-isolated (hence `Sendable`).
        let monitor = Unmanaged<GlobalKeyMonitor>.fromOpaque(userInfo).takeUnretainedValue()
        let captured = extractCapturedEvent(type: type, event: event, monitor: monitor)

        // The tap is installed on `CFRunLoopGetMain()`, so callbacks run synchronously on the main actor.
        let address = UInt(bitPattern: proxy)
        let shouldConsume = MainActor.assumeIsolated {
            // The proxy is valid only on this callback stack.
            let saved = monitor.tapProxy
            monitor.tapProxy = CGEventTapProxy(bitPattern: address)
            defer { monitor.tapProxy = saved }
            return monitor.handleCapturedEvent(captured)
        }
        return shouldConsume ? nil : Unmanaged.passUnretained(event)
    }

    nonisolated private static func extractCapturedEvent(
        type: CGEventType,
        event: CGEvent,
        monitor: GlobalKeyMonitor
    ) -> CapturedTapEvent {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            return .tapDisabled
        }

        // Ignore synthetic keystrokes generated by `RetroactiveCorrector` to prevent feedback loops.
        if event.getIntegerValueField(.eventSourceUserData) == RetroactiveCorrector.syntheticEventMagicTag {
            return .syntheticSelfEvent
        }

        // SECURITY REQUIREMENT: Strictly ignore all keyboard events when Secure Input is active
        // (password boxes, Keychain prompts, sudo). Never read, buffer, or log keystrokes.
        if IsSecureEventInputEnabled() {
            return .secureInput
        }

        switch type {
        case .keyUp:
            return .keyUp(keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode)))

        case .flagsChanged:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let modifiers = convertModifiers(event.flags)
            return .flagsChanged(keyCode: keyCode, modifiers: modifiers)

        case .keyDown:
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let modifiers = convertModifiers(event.flags)
            let isAutoRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            return monitor.captureKeyDown(
                keyCode: keyCode,
                modifiers: modifiers,
                isAutoRepeat: isAutoRepeat,
                character: extractUnicodeString(from: event)
            )

        default:
            return .other
        }
    }

    /// CGEvent is not Sendable. Bring only the permission decision across the
    /// isolation boundary, and never decode text in a protected app.
    nonisolated private func captureKeyDown(
        keyCode: UInt16,
        modifiers: KeyModifierFlags,
        isAutoRepeat: Bool,
        character: @autoclosure () -> String
    ) -> CapturedTapEvent {
        let capture = MainActor.assumeIsolated {
            refreshProtectedContext()
            return !protectedContextActive && !isPaused && !isRecordingShortcut
        }
        return .keyDown(
            keyCode: keyCode, modifiers: modifiers, isAutoRepeat: isAutoRepeat,
            character: capture ? character() : nil
        )
    }

    /// - Returns: `true` if the event should be consumed/suppressed; `false` to pass it through.
    private func handleCapturedEvent(_ captured: CapturedTapEvent) -> Bool {
        switch captured {
        case .tapDisabled:
            interruptMonitoring(reason: .navigation)
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return false

        case .syntheticSelfEvent:
            return false

        case .secureInput:
            if !isSecureInputActive {
                isSecureInputActive = true
                onSecureInputStateChanged?(true)
            }
            interruptMonitoring(reason: .secureInput)
            return false

        case .flagsChanged(let keyCode, let modifiers):
            clearSecureInputFlagIfNeeded()
            handleFlagsChanged(keyCode: keyCode, modifiers: modifiers)
            return false

        case .keyDown(let keyCode, let modifiers, let isAutoRepeat, let character):
            clearSecureInputFlagIfNeeded()
            return processKeyDown(
                keyCode: keyCode,
                modifiers: modifiers,
                isAutoRepeat: isAutoRepeat,
                character: character
            )

        case .keyUp(let keyCode):
            handleKeyUp(keyCode: keyCode)
            return false

        case .other:
            return false
        }
    }

    /// Releasing a letter must not interrupt a pending edit or consume the release.
    func handleKeyUp(keyCode: UInt16) {
        heldWordKeys.remove(keyCode)
    }

    private func clearSecureInputFlagIfNeeded() {
        if isSecureInputActive {
            isSecureInputActive = false
            onSecureInputStateChanged?(false)
        }
    }

    func handleFlagsChanged(keyCode: UInt16, modifiers: KeyModifierFlags) {
        refreshProtectedContext()
        // Releasing the modifiers of a conversion hotkey must not abort that conversion.
        if let side = ModifierKeySide(keyCode: keyCode), modifiers.contains(side.modifierFlag) {
            onPhysicalInput?()
        }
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
                onCycleHotkeyTriggered?()
            }

        case .singleModifierTap(let side):
            // Check single-tap Right/Left Option for Convert Last Word.
            if !protectedContextActive && customConvertShortcut == nil {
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

    /// Processes a physical key without installing a tap. The character is evaluated lazily
    /// under the same capture policy as a live CGEvent. Returns whether to consume the key.
    @discardableResult
    public func handleKeyDown(
        keyCode: UInt16,
        modifiers: KeyModifierFlags = [],
        isAutoRepeat: Bool = false,
        character: @autoclosure () -> String = ""
    ) -> Bool {
        handleCapturedEvent(captureKeyDown(
            keyCode: keyCode, modifiers: modifiers, isAutoRepeat: isAutoRepeat,
            character: character()
        ))
    }

    /// Send ordered key events before the original Space leaves this event tap.
    /// There is no asynchronous delete phase and no synthetic boundary to replay.
    public func replaceAtCurrentSpace(
        word: CommittedWord, replacement: String, boundary: BoundaryKeystroke, bundleID: String?,
        selectLayout: () -> Bool
    ) -> Bool {
        guard let proxy = tapProxy, let owner = wordOwner,
              let bundleID, InlineWordEdit.supportedApps.contains(bundleID),
              !isPaused, !protectedContextActive, !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier == owner, app.bundleIdentifier == bundleID else { return false }
        let field = AccessibilityEditor.inlineField(pid: owner, word: word.text)
        guard InlineWordEdit.accepts(app: bundleID, field: field, word: word,
                                     replacement: replacement, boundary: boundary),
              let events = InlineWordEdit.events(app: bundleID, word: word, replacement: replacement,
                                                 heldKeys: heldWordKeys),
              wordOwner == owner, app.isActive, !IsSecureEventInputEnabled(),
              selectLayout(), app.isActive, !IsSecureEventInputEnabled() else { return false }
        for event in events { event.tapPostEvent(proxy) }
        return true
    }

    private func processKeyDown(
        keyCode: UInt16,
        modifiers: KeyModifierFlags,
        isAutoRepeat: Bool,
        character: String?
    ) -> Bool {
        onPhysicalInput?()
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
                onCycleHotkeyTriggered?()
            }
            return true
        }

        guard !protectedContextActive else { return false }

        // 2. Check manual "Convert Last Word" hotkey (custom override takes precedence).
        let matchesConvert = customConvertShortcut?.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
            ?? convertLastWordHotkey.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
        if matchesConvert {
            if isAutoRepeat || onConvertLastWordHotkey?() == true { return true }
            // Passing through e.g. Cmd+Shift+Z can redo a host edit.
            resetBuffer(reason: .shortcut)
            return false
        }

        // 3. Check dedicated "Undo Last Auto-Switch" hotkey (custom override takes precedence).
        let matchesUndo = customUndoShortcut?.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
            ?? undoAutoSwitchHotkey.matchesKeyDown(keyCode: keyCode, modifiers: modifiers)
        if matchesUndo {
            if isAutoRepeat || onUndoAutoSwitchHotkey?() == true { return true }
            resetBuffer(reason: .shortcut)
            return false
        }

        // 4. Quick-Undo on immediate plain Backspace right after an auto-correction.
        let relevantMods = modifiers.intersection([.shift, .control, .option, .command])
        if keyCode == WordBuffer.KeyCode.backspace && relevantMods.isEmpty && wordBuffer.isEmpty && !isAutoRepeat {
            if onImmediateBackspaceWhenEmpty?() == true {
                return true
            }
        }

        // When paused, pass events straight through without buffering.
        guard let character else {
            return false
        }

        // Herdr consumes a grave prefix and its command key as a shortcut.
        // They are not Markdown and must not suppress all subsequent detection.
        let gravePrefix = keyCode == 50 && character == "`"
            && modifiers.isDisjoint(with: [.shift, .control, .command, .option])
        if usesGravePrefix && (awaitingPrefixKey || gravePrefix) {
            let starting = !awaitingPrefixKey
            resetBuffer(reason: .shortcut)
            awaitingPrefixKey = starting
            return false
        }

        // Track inline Markdown backticks (`...`) so code snippets in Slack/GitHub/Notion aren't auto-switched.
        if character == "`" {
            isInsideInlineCode.toggle()
        } else if keyCode == WordBuffer.KeyCode.returnKey || keyCode == WordBuffer.KeyCode.keypadEnter || keyCode == WordBuffer.KeyCode.escape {
            isInsideInlineCode = false
        }

        // Detect shortcuts that commonly open launchers or URL/search bars (Cmd+Space, Cmd+L, Cmd+K, Cmd+F, Cmd+T, Cmd+E).
        if modifiers.contains(.command) && Self.focusTriggerShortcutKeyCodes.contains(keyCode) && !isAutoRepeat {
            onFocusContextCheckNeeded?(.explicitShortcut)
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
            heldWordKeys.insert(keyCode)
            if wordBuffer.count == 1, tapProxy != nil {
                wordOwner = NSWorkspace.shared.frontmostApplication?.processIdentifier
            }
            onTypingStarted?()
            onCursorContextInvalidated?(.manualReset)
            emitBufferUpdateIfNeeded()
            return false

        case .deletedLastCharacter:
            clearWordTracking()
            onCursorContextInvalidated?(.navigation)
            emitBufferUpdateIfNeeded()
            return false

        case .discarded(let reason):
            clearWordTracking()
            onCursorContextInvalidated?(reason)
            emitBufferUpdateIfNeeded()
            return false

        case .committed(let word):
            defer { clearWordTracking() }
            emitBufferUpdateIfNeeded()
            let boundary = BoundaryKeystroke(
                keyCode: keyCode,
                modifiers: modifiers,
                character: character,
                reason: word.reason
            )
            return onWordCommitted?(word, boundary) ?? false

        case .ignored:
            // The host may still edit or move the caret. In particular, an extra
            // separator breaks the single-space assumption of two-word correction.
            guard !WordBuffer.KeyCode.modifierKeyCodes.contains(keyCode) else { return false }
            let reason: WordBoundaryReason = modifiers.isDisjoint(with: [.command, .control]) ? .navigation : .shortcut
            if wordBuffer.isEmpty {
                onCursorContextInvalidated?(reason)
            } else {
                resetBuffer(reason: reason)
            }
            return false
        }
    }

    /// Keycodes for Cmd+Space (49), Cmd+L (37), Cmd+K (40), Cmd+F (3), Cmd+T (17), Cmd+E (14) which open launchers or URL/search fields.
    private static let focusTriggerShortcutKeyCodes: Set<UInt16> = [49, 37, 40, 3, 17, 14]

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
