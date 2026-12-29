import Foundation
import Testing
@testable import SwitcherCore

private struct Phase10MockOracle: LinguisticOracle {
    var known: [SupportedLanguage: Set<String>] = [:]

    func assess(
        word: String,
        language: SupportedLanguage,
        recentContext: [String],
        checkTypoShield: Bool
    ) -> OracleAssessment {
        let hit = known[language]?.contains(word.lowercased()) ?? false
        return OracleAssessment(
            isKnownSystemWord: hit,
            isCloseTypoInLanguage: false,
            mlLanguageConfidence: 0.0
        )
    }

    func warmUp() {}
}

@Suite("Phase 10 — Browser URL/Search Bar Detection & Bilingual Search Support")
struct Phase10BrowserSearchBarTests {
    private static let usCharToKeyCode: [Character: UInt16] = [
        "q": 12, "w": 13, "e": 14, "r": 15, "t": 17, "y": 16, "u": 32, "i": 34, "o": 31, "p": 35,
        "[": 33, "]": 30, "\\": 42,
        "a": 0, "s": 1, "d": 2, "f": 3, "g": 5, "h": 4, "j": 38, "k": 40, "l": 37, ";": 41, "'": 39,
        "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "n": 45, "m": 46, ",": 43, ".": 47, "/": 44,
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
        "-": 27, "=": 24
    ]

    private let mapper = KeycodeLayoutMapper.staticDefault(russianProfile: .russianStandard)

    private func makeEntries(usKeys: String, activeLanguage: SupportedLanguage) -> [KeystrokeEntry] {
        usKeys.map { ch in
            let lower = Character(ch.lowercased())
            let code = Self.usCharToKeyCode[lower] ?? 0
            let mods: KeyModifierFlags = ch.isUppercase ? [.shift] : []
            let single = KeystrokeEntry(keyCode: code, modifiers: mods, character: String(ch))
            let produced = mapper.project([single], to: activeLanguage)
            return KeystrokeEntry(keyCode: code, modifiers: mods, character: produced)
        }
    }

    private func makeWord(
        usKeys: String,
        activeLanguage: SupportedLanguage,
        reason: WordBoundaryReason = .space
    ) -> CommittedWord {
        CommittedWord(
            entries: makeEntries(usKeys: usKeys, activeLanguage: activeLanguage),
            reason: reason,
            activeLanguage: activeLanguage
        )
    }

    // MARK: - 1. Browser Recognition & Multi-Browser Omnibox Classification

    @Test("FocusContextInspector.isBrowser recognizes major macOS browsers and excludes non-browsers")
    func browserBundleIDRecognition() {
        let browsers = [
            "org.mozilla.firefox",
            "org.mozilla.firefoxdeveloperedition",
            "app.zen-browser.zen",
            "org.mozilla.librewolf",
            "net.waterfox.waterfox",
            "com.google.Chrome",
            "com.google.Chrome.canary",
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
        for bundleID in browsers {
            #expect(FocusContextInspector.isBrowser(bundleID: bundleID), "Expected browser: \(bundleID)")
        }

        let nonBrowsers: [String?] = [
            nil,
            "",
            "com.apple.Notes",
            "com.apple.Terminal",
            "com.tinyspeck.slackmacgap",
            "com.microsoft.VSCode"
        ]
        for bundleID in nonBrowsers {
            #expect(!FocusContextInspector.isBrowser(bundleID: bundleID), "Expected non-browser: \(String(describing: bundleID))")
        }
    }

    @Test("Firefox AXComboBox omnibox with AXDOMIdentifier='urlbar-input' and description classifies as URL Bar")
    func firefoxOmniboxClassification() {
        let firefoxLiveAX = FocusContextInspector.classify(
            ownerBundleID: "org.mozilla.firefox",
            ownerAppName: "Firefox",
            role: "AXComboBox",
            subrole: nil,
            identifier: nil,
            description: "Search with Google or enter address",
            roleDescription: nil,
            placeholder: nil,
            domIdentifier: "urlbar-input",
            title: nil,
            isInsideBrowserToolbar: true
        )
        #expect(firefoxLiveAX == .searchOrURLField(detail: "URL Bar"))

        // Even without toolbar ancestry or description, AXDOMIdentifier="urlbar-input" matches.
        let firefoxDOMOnly = FocusContextInspector.classify(
            ownerBundleID: "org.mozilla.firefox",
            ownerAppName: "Firefox",
            role: "AXComboBox",
            subrole: nil,
            identifier: nil,
            description: nil,
            roleDescription: nil,
            placeholder: nil,
            domIdentifier: "urlbar-input"
        )
        #expect(firefoxDOMOnly == .searchOrURLField(detail: "URL Bar"))

        // Even without DOM id or toolbar, "Search with Google or enter address" matches.
        let firefoxDescOnly = FocusContextInspector.classify(
            ownerBundleID: "org.mozilla.firefox",
            ownerAppName: "Firefox",
            role: "AXComboBox",
            subrole: nil,
            identifier: nil,
            description: "Search with Google or enter address",
            roleDescription: nil,
            placeholder: nil
        )
        #expect(firefoxDescOnly == .searchOrURLField(detail: "URL Bar"))
    }

    @Test("UI-language-independent AXToolbar ancestry detects URL bar across Firefox, Chrome, Safari, Arc, Brave")
    func browserToolbarAncestryDetection() {
        let cases: [(bundleID: String, role: String)] = [
            ("org.mozilla.firefox", "AXComboBox"),
            ("com.google.Chrome", "AXTextField"),
            ("com.apple.Safari", "AXTextField"),
            ("company.thebrowser.Browser", "AXTextField"),
            ("com.brave.Browser", "AXTextField")
        ]

        for tc in cases {
            let result = FocusContextInspector.classify(
                ownerBundleID: tc.bundleID,
                ownerAppName: nil,
                role: tc.role,
                subrole: nil,
                identifier: nil,
                description: "Suchen oder Webadresse eingeben", // non-English localized label
                roleDescription: nil,
                placeholder: nil,
                domIdentifier: nil,
                title: nil,
                isInsideBrowserToolbar: true
            )
            #expect(result == .searchOrURLField(detail: "URL Bar"), "Failed for \(tc.bundleID)")
        }

        // A non-browser toolbar text field with no search hints stays .normal.
        let nonBrowserToolbarField = FocusContextInspector.classify(
            ownerBundleID: "com.apple.Notes",
            ownerAppName: "Notes",
            role: "AXTextField",
            subrole: nil,
            identifier: nil,
            description: "Title",
            roleDescription: nil,
            placeholder: nil,
            isInsideBrowserToolbar: true
        )
        #expect(nonBrowserToolbarField == .normal)
    }

    @Test("Russian-localized browser URL bar hints classify as URL Bar")
    func russianLocalizedURLBarHints() {
        let russianHints = [
            "Адресная строка и строка поиска",
            "Введите веб-адрес или поисковый запрос",
            "Поиск или ввод адреса",
            "Искать в Google или введите адрес",
            "Умное поле поиска"
        ]

        for hint in russianHints {
            let result = FocusContextInspector.classify(
                ownerBundleID: "org.mozilla.firefox",
                ownerAppName: "Firefox",
                role: "AXComboBox",
                subrole: nil,
                identifier: nil,
                description: hint,
                roleDescription: nil,
                placeholder: nil
            )
            #expect(result == .searchOrURLField(detail: "URL Bar"), "Expected URL Bar for Russian hint '\(hint)'")
        }
    }

    @Test("Web search comboboxes classify as Search Field while normal web textareas and form fields stay normal")
    func webSearchComboboxesVsNormalInputs() {
        for prompt in ["Найти", "Search", "Search Google", "Поиск в Google", "Найдётся всё", "Введите запрос"] {
            let result = FocusContextInspector.classify(
                ownerBundleID: "org.mozilla.firefox",
                ownerAppName: "Firefox",
                role: "AXComboBox",
                subrole: nil,
                identifier: nil,
                description: prompt,
                roleDescription: nil,
                placeholder: nil
            )
            #expect(result == .searchOrURLField(detail: "Search Field"), "Expected Search Field for '\(prompt)'")
        }

        let searchbarDOM = FocusContextInspector.classify(
            ownerBundleID: "org.mozilla.firefox",
            ownerAppName: "Firefox",
            role: "AXTextField",
            subrole: nil,
            identifier: nil,
            description: nil,
            roleDescription: nil,
            placeholder: nil,
            domIdentifier: "searchbar"
        )
        #expect(searchbarDOM == .searchOrURLField(detail: "Search Field"))

        // Normal web chat box / AXTextArea stays .normal.
        let chatBox = FocusContextInspector.classify(
            ownerBundleID: "org.mozilla.firefox",
            ownerAppName: "Firefox",
            role: "AXTextArea",
            subrole: nil,
            identifier: nil,
            description: nil,
            roleDescription: "text area",
            placeholder: "Message..."
        )
        #expect(chatBox == .normal)

        // Unrelated browser AXComboBox stays .normal.
        let countrySelect = FocusContextInspector.classify(
            ownerBundleID: "org.mozilla.firefox",
            ownerAppName: "Firefox",
            role: "AXComboBox",
            subrole: nil,
            identifier: nil,
            description: "Country",
            roleDescription: nil,
            placeholder: nil
        )
        #expect(countrySelect == .normal)
    }

    // MARK: - 2. Launcher vs Search/URL Field Policy Separation

    @Test("FocusedContextKind separates launcher suspension from bilingual URL/Search field dictionary-guarded mode")
    func focusedContextPolicySeparation() {
        let normal = FocusedContextKind.normal
        #expect(!normal.prefersEnglish)
        #expect(!normal.suspendsAutoSwitching)
        #expect(!normal.requiresDictionaryMatchForAutoSwitch)

        let launcher = FocusedContextKind.launcher(appName: "Spotlight", bundleID: "com.apple.Spotlight")
        #expect(launcher.prefersEnglish)
        #expect(launcher.suspendsAutoSwitching)
        #expect(!launcher.requiresDictionaryMatchForAutoSwitch)

        let urlBar = FocusedContextKind.searchOrURLField(detail: "URL Bar")
        #expect(urlBar.prefersEnglish)
        #expect(!urlBar.suspendsAutoSwitching)
        #expect(urlBar.requiresDictionaryMatchForAutoSwitch)

        let searchField = FocusedContextKind.searchOrURLField(detail: "Search Field")
        #expect(searchField.prefersEnglish)
        #expect(!searchField.suspendsAutoSwitching)
        #expect(searchField.requiresDictionaryMatchForAutoSwitch)
    }

    // MARK: - 3. Bilingual Search Bar Detection (requireDictionaryMatch: true)

    @Test("Search/URL mode allows dictionary Russian/English queries & cross-script domain recoveries while blocking non-dictionary false switches")
    func bilingualSearchBarDetection() {
        let oracle = Phase10MockOracle(known: [
            .russian: ["погода"]
        ])
        let detector = LanguageDetector(oracle: oracle)
        let searchBarConfig = DetectionConfig(requireDictionaryMatch: true)

        // 3a. Russian search queries typed on EN switch EN -> RU.
        let pogoda = makeWord(usKeys: "gjujlf", activeLanguage: .english)
        let dPogoda = detector.evaluate(
            committedWord: pogoda,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: searchBarConfig
        )
        #expect(dPogoda.action == .switchTo(.russian))
        #expect(dPogoda.winningCandidate?.resolvedReplacementText == "погода")

        let kak = makeWord(usKeys: "rfr", activeLanguage: .english)
        let dKak = detector.evaluate(
            committedWord: kak,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: searchBarConfig
        )
        #expect(dKak.action == .switchTo(.russian))
        #expect(dKak.winningCandidate?.resolvedReplacementText == "как")

        let privetComma = makeWord(usKeys: "ghbdtn,", activeLanguage: .english)
        let dPrivet = detector.evaluate(
            committedWord: privetComma,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: searchBarConfig
        )
        #expect(dPrivet.action == .switchTo(.russian))
        #expect(dPrivet.winningCandidate?.resolvedReplacementText == "привет,")

        // 3b. English curated tech word typed on RU (`цшкупгфкв` -> `wireguard`) switches RU -> EN.
        let wireguard = makeWord(usKeys: "wireguard", activeLanguage: .russian)
        #expect(wireguard.text == "цшкупгфкв")
        let dWireguard = detector.evaluate(
            committedWord: wireguard,
            currentLanguage: .russian,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: searchBarConfig
        )
        #expect(dWireguard.action == .switchTo(.english))
        #expect(dWireguard.winningCandidate?.resolvedReplacementText == "wireguard")

        // 3c. Cross-script domains & alphanumeric tokens on RU recover RU -> EN.
        let ruNasLan = makeWord(usKeys: "nas.lan", activeLanguage: .russian)
        #expect(ruNasLan.text == "тфыюдфт")
        let dNasLan = detector.evaluate(
            committedWord: ruNasLan,
            currentLanguage: .russian,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: searchBarConfig
        )
        #expect(dNasLan.action == .switchTo(.english))
        #expect(dNasLan.winningCandidate?.resolvedReplacementText == "nas.lan")

        let ruGoogleCom = makeWord(usKeys: "google.com", activeLanguage: .russian)
        #expect(ruGoogleCom.text == "пщщпдуюсщь")
        let dGoogleCom = detector.evaluate(
            committedWord: ruGoogleCom,
            currentLanguage: .russian,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: searchBarConfig
        )
        #expect(dGoogleCom.action == .switchTo(.english))
        #expect(dGoogleCom.winningCandidate?.resolvedReplacementText == "google.com")

        let ruQwen4 = makeWord(usKeys: "qwen4", activeLanguage: .russian)
        #expect(ruQwen4.text == "йцут4")
        let dQwen4 = detector.evaluate(
            committedWord: ruQwen4,
            currentLanguage: .russian,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: searchBarConfig
        )
        #expect(dQwen4.action == .switchTo(.english))
        #expect(dQwen4.winningCandidate?.resolvedReplacementText == "qwen4")

        // 3d. Non-dictionary site names, partial URLs, hostnames & brands stay EN in URL/Search mode!
        let mustStayEnglish = [
            "pikabu",
            "habr",
            "rutr",
            "drenera",
            "nas.lan",
            "github.com",
            "ghjuhfvvbhjdfybt" // strong Russian n-grams, NOT in mock/curated dict
        ]
        for token in mustStayEnglish {
            let word = makeWord(usKeys: token, activeLanguage: .english)
            let decision = detector.evaluate(
                committedWord: word,
                currentLanguage: .english,
                candidateLanguages: [.english, .russian],
                mapper: mapper,
                config: searchBarConfig
            )
            #expect(decision.targetLanguage == nil, "Expected '\(token)' to stay EN in URL/Search mode, got \(decision)")
        }

        // Verify the specific guard reason on a strong n-gram-only candidate (`ghjuhfvvbhjdfybt`).
        let ngramOnly = makeWord(usKeys: "ghjuhfvvbhjdfybt", activeLanguage: .english)
        let dNormalMode = detector.evaluate(
            committedWord: ngramOnly,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: DetectionConfig(requireDictionaryMatch: false)
        )
        #expect(dNormalMode.action == .switchTo(.russian))

        let dSearchMode = detector.evaluate(
            committedWord: ngramOnly,
            currentLanguage: .english,
            candidateLanguages: [.english, .russian],
            mapper: mapper,
            config: searchBarConfig
        )
        #expect(dSearchMode.action == .keepCurrent(reason: "Search/URL field requires dictionary match"))
    }
}
