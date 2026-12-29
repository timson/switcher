import Testing
@testable import SwitcherCore

@Suite("Global key routing without a live event tap")
@MainActor
struct GlobalKeyMonitorTests {
    typealias Key = WordBuffer.KeyCode

    @Test("An edit, shortcut or extra separator invalidates the previous correction even with an empty buffer")
    func invalidatesAfterCommit() {
        let inputs: [(UInt16, KeyModifierFlags, String)] = [
            (Key.leftArrow, [], ""), (Key.forwardDelete, [], ""), (Key.backspace, [.option], ""),
            (9, [.command], "v"), (0, [.control], "a"), (6, [.command, .shift], "z"),
            (Key.space, [], " "), (Key.tab, [], "\t"), (Key.returnKey, [], "\r"),
            (Key.keypadEnter, [], "\r"), (Key.escape, [], ""), (18, [.shift], "!"), (122, [], "")
        ]
        for (code, modifiers, text) in inputs {
            let monitor = GlobalKeyMonitor()
            var canUndo = false
            monitor.onWordCommitted = { _, _ in canUndo = true; return true }
            monitor.onImmediateBackspaceWhenEmpty = { canUndo }
            monitor.onCursorContextInvalidated = { reason in
                if reason == .navigation || reason == .shortcut { canUndo = false }
            }
            monitor.handleKeyDown(keyCode: 0, character: "a")
            monitor.handleKeyDown(keyCode: Key.space, character: " ")
            #expect(canUndo)
            let consumed = monitor.handleKeyDown(keyCode: code, modifiers: modifiers, character: text)
            #expect(!consumed)
            #expect(!canUndo, "Key \(code) left stale cursor history")
            #expect(!monitor.handleKeyDown(keyCode: Key.backspace))
        }
    }

    @Test("An unconsumed Backspace cancels a previous-word candidate, and immediate undo remains available")
    func backspace() {
        let monitor = GlobalKeyMonitor()
        var invalidations = 0
        monitor.onCursorContextInvalidated = { if $0 == .navigation { invalidations += 1 } }
        monitor.onImmediateBackspaceWhenEmpty = { true }
        #expect(monitor.handleKeyDown(keyCode: Key.backspace))
        #expect(invalidations == 0)
        monitor.onImmediateBackspaceWhenEmpty = { false }
        #expect(!monitor.handleKeyDown(keyCode: Key.backspace))
        monitor.handleKeyDown(keyCode: 0, character: "a")
        #expect(!monitor.handleKeyDown(keyCode: Key.backspace))
        #expect(invalidations == 2)
    }

    @Test("Modified boundaries pass through intact, except configured hotkeys")
    func modifiedBoundaries() {
        let monitor = GlobalKeyMonitor()
        monitor.cycleHotkey = .disabled
        monitor.onWordCommitted = { _, _ in
            Issue.record("Modified boundary reached auto-correction")
            return true
        }
        for code in [Key.returnKey, Key.keypadEnter, Key.tab, Key.space] {
            for flags: KeyModifierFlags in [.shift, .option, .control, .command] {
                monitor.handleKeyDown(keyCode: 0, character: "a")
                #expect(!monitor.handleKeyDown(keyCode: code, modifiers: flags))
                #expect(monitor.currentBufferedEntries.isEmpty)
            }
        }

        var cycles = 0
        monitor.cycleHotkey = .optionSpace
        monitor.onCycleHotkeyTriggered = { cycles += 1 }
        #expect(monitor.handleKeyDown(keyCode: Key.space, modifiers: .option))
        #expect(cycles == 1)
        monitor.customConvertShortcut = CustomShortcut(keyCode: Key.tab, modifiers: .option)
        monitor.onConvertLastWordHotkey = { true }
        #expect(monitor.handleKeyDown(keyCode: Key.tab, modifiers: .option))
    }

    @Test("Both focus checks block Unicode extraction, diagnostics and edits while preserving layout controls")
    func protectedApps() {
        for usingProvider in [true, false] {
            let monitor = GlobalKeyMonitor()
            monitor.handleKeyDown(keyCode: 0, character: "a")
            var cleared = false
            var cycles = 0
            var readCount = 0
            func readCharacter() -> String {
                readCount += 1
                return "x"
            }
            monitor.isBufferDiagnosticsActive = true
            monitor.onCursorContextInvalidated = { if $0 == .secureInput { cleared = true } }
            monitor.onBufferUpdated = { word, codes in
                #expect(word.isEmpty && codes.isEmpty)
            }
            monitor.onCycleHotkeyTriggered = { cycles += 1 }
            monitor.onDirectLanguageHotkeyTriggered = { _ in cycles += 1 }
            monitor.onWordCommitted = { _, _ in Issue.record("Committed protected text"); return true }
            monitor.onConvertLastWordHotkey = { Issue.record("Converted protected text"); return true }
            monitor.onUndoAutoSwitchHotkey = { Issue.record("Undo in protected app"); return true }
            monitor.onImmediateBackspaceWhenEmpty = { Issue.record("Quick undo in protected app"); return true }
            monitor.isProtectedAppProvider = { usingProvider }
            monitor.isProtectedApp = !usingProvider
            let consumed = monitor.handleKeyDown(keyCode: 7, character: readCharacter())
            #expect(!consumed)
            #expect(cleared)
            #expect(readCount == 0)
            #expect(monitor.currentBufferedEntries.isEmpty)
            #expect(!monitor.handleKeyDown(keyCode: Key.space))
            #expect(!monitor.handleKeyDown(keyCode: 6, modifiers: [.command, .shift]))
            #expect(!monitor.handleKeyDown(keyCode: 6, modifiers: [.control, .option]))
            #expect(!monitor.handleKeyDown(keyCode: Key.backspace))
            monitor.convertLastWordHotkey = .singleRightOption
            monitor.handleFlagsChanged(keyCode: 61, modifiers: .option)
            monitor.handleFlagsChanged(keyCode: 61, modifiers: [])
            #expect(monitor.handleKeyDown(keyCode: Key.space, modifiers: .option))
            monitor.directLanguageHotkeys = .leftRightShift
            monitor.handleFlagsChanged(keyCode: 56, modifiers: .shift)
            monitor.handleFlagsChanged(keyCode: 56, modifiers: [])
            #expect(cycles == 2)
            monitor.isProtectedAppProvider = nil
            monitor.isProtectedApp = false
            monitor.isBufferDiagnosticsActive = false
            monitor.handleKeyDown(keyCode: 7, character: readCharacter())
            #expect(readCount == 1)
            #expect(monitor.currentWordSnapshot.word == "x")
        }
    }

    @Test("Input interrupts pending edits before dispatch, while hotkey releases do not")
    func interruptions() {
        let monitor = GlobalKeyMonitor()
        var events: [String] = []
        monitor.onPhysicalInput = { events.append("interrupt") }
        monitor.onConvertLastWordHotkey = { events.append("convert"); return true }
        monitor.handleFlagsChanged(keyCode: 55, modifiers: .command)
        monitor.handleKeyDown(keyCode: 6, modifiers: [.command, .shift])
        monitor.handleFlagsChanged(keyCode: 55, modifiers: [])
        #expect(events == ["interrupt", "interrupt", "convert"])
        monitor.handleKeyDown(keyCode: 0, character: "a")
        monitor.handleMouseDown()
        #expect(events.count == 5)
        #expect(monitor.currentBufferedEntries.isEmpty)
        monitor.handleKeyDown(keyCode: 0, character: "a")
        monitor.stop()
        #expect(events.count == 7)
        #expect(monitor.currentBufferedEntries.isEmpty)
    }
}
