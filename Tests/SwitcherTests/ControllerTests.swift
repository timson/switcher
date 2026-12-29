import Foundation
import Testing
@testable import SwitcherCore
@testable import Switcher

/// A two-field editor that handles unconsumed keys as a chat client would.
@MainActor
private final class Field: FocusedTextEditor {
    var text = ""
    var isFocused = true
    var range = NSRange(location: 0, length: 0)
    var selection: NSRange? { range }
    var delivery: EditDelivery = .applied
    var writes = 0
    var afterSelection: (() -> Void)?
    var pendingInsertion: String?

    func text(in range: NSRange) -> String? {
        guard let r = Range(range, in: text) else { return nil }
        return String(text[r])
    }

    func select(_ range: NSRange) -> Bool {
        guard Range(range, in: text) != nil else { return false }
        self.range = range
        afterSelection?()
        return true
    }

    func insert(_ value: String) {
        guard let r = Range(range, in: text) else {
            Issue.record("Invalid selection")
            return
        }
        text.replaceSubrange(r, with: value)
        range = NSRange(location: range.location + value.utf16.count, length: 0)
    }

    func replaceSelection(with text: String, method: TextInjectionMethod, allowEvents: Bool) -> EditDelivery {
        guard isFocused, delivery != .unavailable, delivery != .posted || allowEvents else { return .unavailable }
        writes += 1
        if delivery == .applied { insert(text) }
        if delivery == .posted { pendingInsertion = text }
        return delivery
    }
}

@MainActor
private final class Editor {
    typealias Key = WordBuffer.KeyCode
    let first = Field()
    let second = Field()
    var active: Field { first.isFocused ? first : second }
    var time = Date(timeIntervalSince1970: 1_000)
    var instant = ContinuousClock.now
    var sent: [String] = []
    var layoutAvailable = true
    let defaults: UserDefaults
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let suite = "switcher.tests.controller." + UUID().uuidString
    private(set) var controller: AppController!

    init() {
        second.isFocused = false
        defaults = UserDefaults(suiteName: suite)!
        let settings = AppSettings(defaults: defaults)
        settings.showMicroHUD = false
        let apps = AppExclusionManager(defaults: defaults)
        apps.updateFrontmostApplication(bundleIdentifier: "example.chat", localizedName: "Chat")
        func source(_ language: SupportedLanguage, _ id: String) -> InputSourceDescriptor {
            .init(id: id, localizedName: id, languageCodes: [language.rawValue], language: language)
        }
        let english = source(.english, "ABC")
        let inputs = InputSourceManager(
            sources: [english, source(.russian, "Russian"), source(.russian, "Russian-Phonetic")],
            selected: english, select: { [weak self] _ in self?.layoutAvailable == true }
        )
        controller = AppController(
            settings: settings, permissions: PermissionsManager(monitor: false), inputSources: inputs,
            exclusions: apps, corrector: RetroactiveCorrector(now: { [weak self] in self?.instant ?? .now }) { [weak self] in self?.active },
            adaptiveLearner: AdaptiveLearningStore(defaults: defaults), oracle: NullLinguisticOracle(),
            dotfilesStore: DotfilesConfigStore(configURL: directory.appendingPathComponent("config.json")),
            now: { [weak self] in self?.time ?? .distantPast }, observeSystem: false
        )
    }

    func cleanup() {
        controller.corrector.cancel()
        controller.settings.syncDotfilesConfig = false
        controller = nil
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    func key(_ code: UInt16, _ text: String = "", _ flags: KeyModifierFlags = []) -> Bool {
        let consumed = controller.keyMonitor.handleKeyDown(keyCode: code, modifiers: flags, character: text)
        if consumed || flags.contains(.command) || flags.contains(.control) { return consumed }
        switch code {
        case Key.returnKey, Key.keypadEnter:
            if flags.contains(.shift) { active.insert("\n") } else { sent.append(active.text) }
        case Key.tab:
            first.isFocused.toggle()
            second.isFocused.toggle()
        case Key.leftArrow:
            active.range = NSRange(location: max(0, active.range.location - 1), length: 0)
        case Key.backspace:
            if active.range.length == 0 && active.range.location > 0 {
                active.range = NSRange(location: active.range.location - 1, length: 1)
            }
            active.insert("")
        default:
            active.insert(text)
        }
        return false
    }

    func type(_ string: String, on layout: StaticLayoutProfile = .englishUS) {
        for ch in string {
            if ch == " " { key(Key.space, " "); continue }
            guard let code = (UInt16(0)...UInt16(50)).first(where: {
                layout.character(forKeyCode: $0, shifted: ch.isUppercase) == String(ch)
            }) else { Issue.record("Unknown test key"); return }
            key(code, String(ch), ch.isUppercase ? .shift : [])
        }
    }

    func settle() async throws {
        let limit = ContinuousClock.now + .seconds(2)
        while controller.corrector.isInjecting && ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(!controller.corrector.isInjecting)
    }
}

@MainActor
@Suite("Controller and editor event sequences")
struct ControllerTests {
    typealias Key = WordBuffer.KeyCode

    @Test("Return and Tab reach the host once. Undo never replays an action")
    func actionKeys() {
        let e = Editor()
        defer { e.cleanup() }
        e.type("ghbdtn")
        e.key(Key.returnKey, "\r", .shift)
        #expect(e.first.text == "ghbdtn\n")
        #expect(e.sent.isEmpty)
        e.type("ghbdtn")
        e.key(Key.returnKey, "\r")
        #expect(e.sent == ["ghbdtn\nпривет"])
        #expect(!e.key(6, "z", [.control, .option]))
        #expect(!e.controller.canUndoLastAutoSwitch)
        #expect(e.sent.count == 1)
        e.controller.selectLanguage(.english)
        e.type("ghbdtn")
        e.key(Key.tab, "\t")
        #expect(e.second.isFocused && e.first.text.hasSuffix("привет"))
        #expect(!e.key(Key.backspace))
        #expect(!e.controller.convertLastWord())
        #expect(e.second.text.isEmpty && e.second.writes == 0)
    }

    @Test("Two-word edits need exactly one separator and verified text")
    func adjacency() async throws {
        for (input, output) in [
            ("yt ghbdtn ", "не привет "), ("yt  ghbdtn ", "yt  привет "), ("ghbdtn ", "привет ")
        ] {
            let e = Editor()
            defer { e.cleanup() }
            e.type(input)
            try await e.settle()
            #expect(e.first.text == output)
            #expect(e.first.range == NSRange(location: output.utf16.count, length: 0))
            #expect(e.controller.canUndoLastAutoSwitch)
            #expect(e.key(Key.backspace))
            #expect(e.first.text == input)
            #expect(e.controller.currentLanguage == .english)
            #expect(!e.controller.canUndoLastAutoSwitch)
        }
    }

    @Test("Space replaces a highlighted browser suggestion before correcting the typed prefix")
    func browserCompletion() async throws {
        let e = Editor()
        defer { e.cleanup() }
        e.controller.activateApp(bundleID: "org.mozilla.firefox", name: "Firefox")
        e.type("ghbdtn")
        e.first.insert("suggestion")
        e.first.range = NSRange(location: 6, length: 10)
        #expect(!e.key(Key.space, " "))
        try await e.settle()
        #expect(e.first.text == "привет ")
        #expect(e.controller.currentLanguage == .russian)
        #expect(e.controller.canUndoLastAutoSwitch)
    }

    @Test("Immediate Space preserves the last letter and never rewrites correctly typed now")
    func fastWords() async throws {
        for (layout, input, output) in [
            (StaticLayoutProfile.englishUS, "now ", "now "),
            (.englishUS, "ghbdtn ", "привет "),
            (.russianStandard, "тщц ", "now ")
        ] {
            let e = Editor()
            defer { e.cleanup() }
            e.controller.activateApp(bundleID: "org.mozilla.firefox", name: "Firefox")
            e.controller.selectLanguage(layout.language)
            e.type(input, on: layout)
            try await e.settle()
            #expect(e.first.text == output)
            #expect(e.first.writes == (input == output ? 0 : 1))
            #expect(e.first.range == NSRange(location: output.utf16.count, length: 0))
        }
    }

    @Test("Moving the caret, pasting, changing field or changing the underlying word cancels undo")
    func invalidateUndo() async throws {
        for action in ["left", "paste", "field", "edit", "timeout", "move"] {
            let e = Editor()
            defer { e.cleanup() }
            e.type("ghbdtn ")
            try await e.settle()
            #expect(e.controller.canUndoLastAutoSwitch)
            switch action {
            case "left": e.key(Key.leftArrow)
            case "paste": e.key(9, "v", .command)
            case "field":
                e.first.isFocused = false
                e.second.isFocused = true
                e.second.insert("привет ")
            case "edit": e.first.text = "замена "
            case "move": e.first.insert("привет ")
            default: e.time.addTimeInterval(5)
            }
            #expect(!e.key(Key.backspace), "Stale undo consumed Backspace after \(action)")
            if action == "left" { #expect(e.first.text == "приве ") }
            if action == "field" { #expect(e.second.text == "привет") }
            #expect(e.first.writes == 1)
            #expect(e.second.writes == 0)
            #expect(e.controller.adaptiveLearner.allIgnoredWords.isEmpty)
        }
    }

    @Test("New typing, changed text, focus loss and protected contexts interrupt a pending edit")
    func interruptions() async throws {
        for action in ["typing", "focus", "changed", "protected", "pause", "secure", "layout", "click"] {
            let e = Editor()
            defer { e.cleanup() }
            e.controller.settings.showBufferDiagnostics = true
            e.controller.setMenuBarPopoverVisible(true)
            e.type("ghbdtn ")
            #expect(e.controller.corrector.isInjecting)
            switch action {
            case "typing": e.type("x")
            case "focus":
                e.first.isFocused = false
                e.second.isFocused = true
                e.second.insert("ghbdtn ")
            case "changed": e.first.text = "edited "
            case "protected": e.controller.activateApp(bundleID: "com.1password.1password", name: "Vault")
            case "pause": e.controller.isPaused = true
            case "secure": e.controller.keyMonitor.resetBuffer(reason: .secureInput)
            case "layout": e.controller.selectLanguage(.russian)
            default: e.controller.keyMonitor.handleMouseDown()
            }
            try await e.settle()
            #expect(e.first.writes == 0 && e.second.writes == 0)
            #expect(e.controller.diagnostics.autoSwitchCount == 0)
            #expect(!e.controller.canUndoLastAutoSwitch)
            if action == "typing" { #expect(e.first.text == "ghbdtn x") }
        }
    }

    @Test("Protected apps skip collection, manual selection and history, with diagnostics opt-in")
    func privacy() {
        let e = Editor()
        defer { e.cleanup() }
        let app = e.controller!
        #expect(!app.settings.showBufferDiagnostics)
        e.type("sample unfinished")
        app.settings.showBufferDiagnostics = true
        app.setMenuBarPopoverVisible(true)
        #expect(app.diagnostics.currentWordBuffer.isEmpty)
        e.key(Key.space, " ")
        #expect(app.diagnostics.recentCommittedWords.isEmpty)
        e.type("hello ")
        #expect(app.diagnostics.recentCommittedWords.first?.text == "hello")
        app.settings.showBufferDiagnostics = false
        #expect(app.diagnostics.lastDetectionDecision == nil)
        #expect(app.diagnostics.recentCommittedWords.isEmpty)
        app.settings.showBufferDiagnostics = true
        e.type("test ")
        app.activateApp(bundleID: "com.1password.1password", name: "Vault")
        e.type("sample ")
        e.first.range = NSRange(location: 0, length: 6)
        #expect(!app.convertLastWord())
        #expect(app.keyMonitor.currentBufferedEntries.isEmpty)
        #expect(app.diagnostics.currentWordBuffer.isEmpty)
        #expect(app.diagnostics.recentCommittedWords.isEmpty)
        #expect(app.diagnostics.lastDetectionDecision == nil)
        #expect(e.first.writes == 0)
    }

    @Test("Selection conversion and immediate layout preference updates use the latest mapper")
    func mapping() {
        let e = Editor()
        defer { e.cleanup() }
        let app = e.controller!
        app.settings.setPreferredSourceID("Russian-Phonetic", for: .russian)
        e.first.insert("gg")
        e.first.range = NSRange(location: 0, length: 2)
        #expect(app.convertLastWord())
        #expect(e.first.text == "гг")
        #expect(app.inputSources.currentSource?.id == "Russian-Phonetic")
        app.selectLanguage(.english)
        app.settings.setPreferredSourceID("Russian", for: .russian)
        e.type("gg")
        #expect(app.convertLastWord())
        #expect(e.first.text == "ггпп")
    }

    @Test("Paused automatic layout policies leave manual controls usable")
    func pausedFocus() {
        let e = Editor()
        defer { e.cleanup() }
        let app = e.controller!
        app.isPaused = true
        app.selectLanguage(.russian)
        app.activateApp(bundleID: "com.apple.Terminal", name: "Terminal")
        #expect(app.currentLanguage == .russian)
        app.activateApp(bundleID: "com.apple.Spotlight", name: "Spotlight")
        #expect(app.currentLanguage == .russian)
        app.isPaused = false
        app.activateApp(bundleID: "com.apple.Terminal", name: "Terminal")
        #expect(app.currentLanguage == .english)
    }

    @Test("Unsupported edits and layout failures never publish success or learn from an attempted edit")
    func editFailures() async throws {
        for action in ["unsupported", "layout", "queuedOnly", "uncertain"] {
            let e = Editor()
            defer { e.cleanup() }
            let app = e.controller!
            app.settings.showBufferDiagnostics = true
            app.setMenuBarPopoverVisible(true)
            if action == "layout" { e.layoutAvailable = false }
            if action == "unsupported" { e.first.delivery = .unavailable }
            if action == "queuedOnly" { e.first.delivery = .posted }
            if action == "uncertain" { e.first.delivery = .uncertain }
            e.type("ghbdtn ")
            try await e.settle()
            #expect(app.diagnostics.autoSwitchCount == 0)
            #expect(app.diagnostics.lastAutoSwitchSummary == nil)
            #expect(!app.canUndoLastAutoSwitch)
            #expect(app.statusError != nil)
            #expect(app.currentLanguage == .english)
            #expect(app.adaptiveLearner.learnedSwitchRules.isEmpty)
            #expect(e.first.pendingInsertion == nil)
            if action != "layout" {
                #expect(e.first.range == NSRange(location: 7, length: 0))
                #expect(e.first.text == "ghbdtn ")
            }
        }
    }

    @Test("Slow selection, text mutation and focus loss before replacement abort the write")
    func preflightChecks() {
        for action in ["timeout", "field", "text"] {
            let e = Editor()
            defer { e.cleanup() }
            e.type("ghbdtn")
            e.first.afterSelection = { [weak e] in
                guard let e else { return }
                e.first.afterSelection = nil
                switch action {
                case "timeout": e.instant += .milliseconds(60)
                case "text": e.first.text = "edited"
                default:
                    e.first.isFocused = false
                    e.second.isFocused = true
                }
            }
            #expect(!e.key(Key.returnKey))
            #expect(e.sent.count == 1)
            #expect(e.first.writes == 0 && e.second.writes == 0)
            #expect(e.controller.currentLanguage == .english)
            #expect(!e.controller.canUndoLastAutoSwitch)
            if action == "timeout" { #expect(e.first.range == NSRange(location: 6, length: 0)) }
        }
    }

    @Test("Only a verified user selection may use delayed input. Success requires readback")
    func delayedSelection() async throws {
        for action in ["delivered", "ignored", "wrongText", "focus", "typing"] {
            let e = Editor()
            defer { e.cleanup() }
            e.first.delivery = .posted
            e.first.insert("🌿ghbdtn")
            e.first.range = NSRange(location: 2, length: 6)
            let app = e.controller!
            app.settings.showBufferDiagnostics = true
            app.setMenuBarPopoverVisible(true)
            #expect(app.convertLastWord())
            #expect(e.first.pendingInsertion == "привет")
            #expect(app.currentLanguage == .english)
            #expect(app.diagnostics.lastAutoSwitchSummary == nil)
            switch action {
            case "delivered": e.first.insert(try #require(e.first.pendingInsertion))
            case "wrongText": e.first.insert("замена")
            case "focus":
                e.first.isFocused = false
                e.second.isFocused = true
            case "typing": e.type("x")
            default: break
            }
            try await e.settle()
            if action == "delivered" {
                #expect(app.currentLanguage == .russian)
                #expect(e.first.text == "🌿привет")
                #expect(app.diagnostics.lastAutoSwitchSummary != nil)
                #expect(app.diagnostics.editTimeMs != nil)
            } else {
                #expect(app.currentLanguage == .english)
                #expect(app.diagnostics.lastAutoSwitchSummary == nil)
                #expect(e.second.writes == 0)
                if action == "ignored" || action == "wrongText" { #expect(app.statusError != nil) }
            }
            #expect(!app.canUndoLastAutoSwitch)
        }
    }

    @Test("A custom CLI import wins over a different sync file and previously scheduled writes")
    func cliImport() async throws {
        let e = Editor()
        defer { e.cleanup() }
        let app = e.controller!
        app.settings.syncDotfilesConfig = true
        #expect(app.exportDotfilesConfig())
        let custom = DotfilesConfigStore(configURL: e.directory.appendingPathComponent("custom.json"))
        var config = try app.dotfilesStore.read()
        config.settings.minimumWordLength = 5
        try custom.write(config)
        app.settings.minimumWordLength = 2
        let revision = try DotfilesConfigStore.stageCLIImport(try custom.read(), defaults: e.defaults)
        app.importCLIConfig(revision: revision, defaults: e.defaults)
        #expect(app.settings.minimumWordLength == 5)
        try await Task.sleep(for: .milliseconds(600))
        #expect(try app.dotfilesStore.read() == config)
    }
}
