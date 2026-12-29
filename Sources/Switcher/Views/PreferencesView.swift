import SwiftUI
import AppKit
import SwitcherCore

struct PreferencesView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            controller.permissions.refreshStatus()
            controller.refreshInputSources()
            controller.exclusions.refreshFrontmostApp()
        }
        .onDisappear {
            controller.shortcutRecorder.stopRecording()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let appIcon = NSApp.applicationIconImage {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    Text(controller.menuBarBadge)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .frame(width: 30, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.16)))
                        .foregroundStyle(Color.accentColor)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Switcher")
                        .font(.system(size: 13, weight: .semibold))
                    Text("v\(SwitcherCLI.appVersion)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ForEach(PreferencesTab.allCases) { tab in
                sidebarButton(for: tab)
            }

            Spacer()

            // Compact live health footer
            HStack(spacing: 6) {
                Circle()
                    .fill(controller.isAccessibilityGranted && controller.isMonitoringActive ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(controller.isAccessibilityGranted && controller.isMonitoringActive ? "Engine Active" : "Check Access")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .frame(width: 176)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private func sidebarButton(for tab: PreferencesTab) -> some View {
        let isSelected = controller.selectedPreferencesTab == tab
        return Button {
            controller.shortcutRecorder.stopRecording()
            controller.selectedPreferencesTab = tab
        } label: {
            HStack(spacing: 8) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? Color.white : Color.accentColor)

                Text(tab.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)

                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isSelected ? Color.accentColor : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    // MARK: - Detail Content

    @ViewBuilder
    private var detailPane: some View {
        switch controller.selectedPreferencesTab {
        case .general:
            generalTab
        case .languages:
            languagesTab
        case .shortcuts:
            shortcutsTab
        case .apps:
            appsTab
        case .dictionaryAndCLI:
            dictionaryAndCLITab
        }
    }

    // MARK: - 1. General Tab

    private var generalTab: some View {
        Form {
            Section("Status & Permissions") {
                HStack(spacing: 10) {
                    Image(systemName: controller.isAccessibilityGranted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(controller.isAccessibilityGranted ? .green : .orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(controller.isAccessibilityGranted ? "Accessibility Access Granted" : "Accessibility Permission Required")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(
                            controller.isMonitoringActive
                                ? "Global keystroke monitor (CGEventTap) is running."
                                : "Required to intercept global hotkeys and fix mistyped words."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !controller.isAccessibilityGranted {
                        Button("Grant Access") {
                            controller.requestAccessibilityPermission()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button("Settings") {
                            controller.openAccessibilitySettings()
                        }
                        .controlSize(.small)
                    } else {
                        Button("Restart Tap") {
                            controller.restartMonitoring()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, 2)
            }

            Section("Behavior & Startup") {
                Toggle("Launch Switcher at Login", isOn: Binding(
                    get: { controller.launchAtLogin },
                    set: { controller.launchAtLogin = $0 }
                ))

                Toggle("Auto-English in Spotlight, Raycast, Alfred & URL/Search bars (allows RU/EN search)", isOn: Binding(
                    get: { controller.settings.autoEnglishInLaunchersAndSearch },
                    set: { controller.settings.autoEnglishInLaunchersAndSearch = $0 }
                ))

                Toggle("Remember keyboard layout per application", isOn: Binding(
                    get: { controller.settings.rememberLayoutPerApp },
                    set: { controller.settings.rememberLayoutPerApp = $0 }
                ))
            }

            Section("Visual & Audio Feedback") {
                Toggle("Show country flags next to language codes (🇺🇸 EN / 🇷🇺 RU / 🇮🇱 HE)", isOn: Binding(
                    get: { controller.settings.showLanguageFlags },
                    set: { controller.settings.showLanguageFlags = $0 }
                ))

                Toggle("Show floating Micro-HUD pill (EN → RU) on switch", isOn: Binding(
                    get: { controller.settings.showMicroHUD },
                    set: { controller.settings.showMicroHUD = $0 }
                ))

                if controller.settings.showMicroHUD {
                    HStack {
                        Picker("HUD Position", selection: Binding(
                            get: { controller.settings.microHUDPosition },
                            set: { controller.settings.microHUDPosition = $0 }
                        )) {
                            ForEach(MicroHUDPosition.allCases) { pos in
                                Text(pos.title).tag(pos)
                            }
                        }

                        Button("Preview") {
                            controller.previewMicroHUD()
                        }
                        .controlSize(.small)
                    }
                }

                Toggle("Play subtle sound cue on auto-correction", isOn: Binding(
                    get: { controller.settings.playSoundOnAutoCorrect },
                    set: { controller.settings.playSoundOnAutoCorrect = $0 }
                ))

                Toggle("Show Live Detection Inspector in Menu Bar popover", isOn: Binding(
                    get: { controller.settings.showBufferDiagnostics },
                    set: { controller.settings.showBufferDiagnostics = $0 }
                ))
            }

            Section("Privacy & Updates") {
                Label {
                    Text("Detection runs locally. Secure Input and supported password managers are excluded. Learning saves words from undos and manual conversions in preferences. The optional inspector keeps up to eight words in memory. Update checks contact GitHub only when clicked.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Button(controller.isCheckingForUpdates ? "Checking…" : "Check for Updates…") {
                        controller.checkForUpdates()
                    }
                    .controlSize(.small)
                    .disabled(controller.isCheckingForUpdates)

                    if let msg = controller.updateStatusMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if let url = controller.availableUpdateURL {
                        Button("Open Release") {
                            NSWorkspace.shared.open(url)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 2. Languages & Detection Tab

    private var languagesTab: some View {
        Form {
            Section {
                ForEach(controller.visibleLanguages) { language in
                    let installed = controller.inputSources.sourcesByLanguage[language] ?? []

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Text(language.formattedBadge(showFlag: controller.settings.showLanguageFlags))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .frame(minWidth: 28, minHeight: 22)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.14)))

                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(language.displayName) · \(language.nativeName)")
                                    .font(.system(size: 12.5, weight: .medium))
                                if installed.isEmpty {
                                    Text("Not enabled in macOS Keyboard Settings")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                } else if installed.count == 1, let single = installed.first {
                                    Text(single.localizedName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            Toggle("Cycle", isOn: Binding(
                                get: { controller.settings.isLanguageEnabled(language) },
                                set: { controller.settings.setLanguage(language, enabled: $0) }
                            ))
                            .toggleStyle(.checkbox)
                            .disabled(controller.settings.cycleLanguages.count == 1 && controller.settings.isLanguageEnabled(language))

                            Toggle("Auto", isOn: Binding(
                                get: { controller.settings.isAutoSwitchLanguageEnabled(language) },
                                set: { controller.settings.setAutoSwitchLanguage(language, enabled: $0) }
                            ))
                            .toggleStyle(.checkbox)
                            .disabled(!controller.settings.isLanguageEnabled(language))
                        }

                        if installed.count > 1 {
                            Picker("Preferred Layout", selection: Binding(
                                get: { controller.settings.preferredSourceID(for: language) ?? installed.first?.id ?? "" },
                                set: { controller.settings.setPreferredSourceID($0, for: language) }
                            )) {
                                ForEach(installed) { source in
                                    Text(source.localizedName).tag(source.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .font(.caption)
                            .padding(.leading, 38)
                        }
                    }
                    .padding(.vertical, 2)
                }

                HStack {
                    Button("Refresh Input Sources") {
                        controller.refreshInputSources()
                    }
                    .controlSize(.small)

                    Spacer()

                    Button("Open macOS Keyboard Settings…") {
                        controller.openKeyboardInputSourcesSettings()
                    }
                    .controlSize(.small)
                }
            } header: {
                Text("Enabled Languages")
            } footer: {
                Text("Enable Cycle to include a language in manual hotkeys; enable Auto to include it in automatic detection. Extra layouts (UK, AR, DE, FR, ES, PL) appear automatically once added in macOS Keyboard Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Automatic Detection Engine") {
                Toggle("Enable Automatic Language Switching", isOn: Binding(
                    get: { controller.settings.isAutoSwitchEnabled },
                    set: { controller.settings.isAutoSwitchEnabled = $0 }
                ))

                Toggle("On-Device Apple AI & System Dictionaries (NSSpellChecker + NaturalLanguage)", isOn: Binding(
                    get: { controller.settings.useOnDeviceAI },
                    set: { controller.settings.useOnDeviceAI = $0 }
                ))
                .disabled(!controller.settings.isAutoSwitchEnabled)

                Toggle("Typo Shield (protects 1-letter typos like 'teh' or 'helo')", isOn: Binding(
                    get: { controller.settings.enableTypoShield },
                    set: { controller.settings.enableTypoShield = $0 }
                ))
                .disabled(!controller.settings.isAutoSwitchEnabled || !controller.settings.useOnDeviceAI)

                Picker("Sensitivity", selection: Binding(
                    get: { controller.settings.detectionSensitivity },
                    set: { controller.settings.detectionSensitivity = $0 }
                )) {
                    ForEach(DetectionSensitivity.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                .disabled(!controller.settings.isAutoSwitchEnabled)

                Picker("Minimum Word Length", selection: Binding(
                    get: { controller.settings.minimumWordLength },
                    set: { controller.settings.minimumWordLength = $0 }
                )) {
                    ForEach(2...5, id: \.self) { count in
                        Text("\(count) characters").tag(count)
                    }
                }
                .disabled(!controller.settings.isAutoSwitchEnabled)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 3. Shortcuts & Correction Tab

    private var shortcutsTab: some View {
        Form {
            Section("Cycle Keyboard Layout") {
                Picker("Preset", selection: Binding(
                    get: { controller.settings.cycleHotkey },
                    set: { controller.settings.cycleHotkey = $0 }
                )) {
                    ForEach(CycleHotkeyPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .disabled(controller.settings.customCycleShortcut != nil)

                ShortcutRecorderRow(
                    label: "Custom Shortcut",
                    slot: .cycleLayout,
                    currentCustom: controller.settings.customCycleShortcut,
                    recorder: controller.shortcutRecorder,
                    onRecord: { controller.settings.customCycleShortcut = $0 },
                    onClear: { controller.settings.customCycleShortcut = nil }
                )

                Picker("Direct Left/Right Keys", selection: Binding(
                    get: { controller.settings.directLanguageHotkeys },
                    set: { controller.settings.directLanguageHotkeys = $0 }
                )) {
                    ForEach(DirectLanguageHotkeyPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }

                if controller.settings.customCycleShortcut == nil && controller.settings.cycleHotkey == .doubleTapShift {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Double-Tap Window")
                            Spacer()
                            Text("\(Int(controller.settings.doubleTapIntervalMs)) ms")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { controller.settings.doubleTapIntervalMs },
                                set: { controller.settings.doubleTapIntervalMs = $0 }
                            ),
                            in: 200...600,
                            step: 25
                        )
                    }
                }
            }

            Section("Convert Last Word & Highlighted Selection") {
                Toggle("Automatically correct mistyped word on Space / Enter / punctuation", isOn: Binding(
                    get: { controller.settings.isRetroactiveAutoCorrectEnabled },
                    set: { controller.settings.isRetroactiveAutoCorrectEnabled = $0 }
                ))
                .disabled(!controller.settings.isAutoSwitchEnabled)

                Toggle("Fix accidental double capitals (ПРивет → Привет, HEllo → Hello)", isOn: Binding(
                    get: { controller.settings.fixDoubleCapitals },
                    set: { controller.settings.fixDoubleCapitals = $0 }
                ))
                .disabled(!controller.settings.isRetroactiveAutoCorrectEnabled)

                Picker("Preset", selection: Binding(
                    get: { controller.settings.convertLastWordHotkey },
                    set: { controller.settings.convertLastWordHotkey = $0 }
                )) {
                    ForEach(ConvertLastWordHotkeyPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .disabled(controller.settings.customConvertShortcut != nil)

                ShortcutRecorderRow(
                    label: "Custom Shortcut",
                    slot: .convertLastWord,
                    currentCustom: controller.settings.customConvertShortcut,
                    recorder: controller.shortcutRecorder,
                    onRecord: { controller.settings.customConvertShortcut = $0 },
                    onClear: { controller.settings.customConvertShortcut = nil }
                )

                Picker("Selected Text Insertion", selection: Binding(
                    get: { controller.settings.textInjectionMethod },
                    set: { controller.settings.textInjectionMethod = $0 }
                )) {
                    ForEach(TextInjectionMethod.allCases) { method in
                        Text(method.title).tag(method)
                    }
                }
                Text("Herdr, Codex and Firefox can correct a word on Space using keystrokes. Quick undo requires a verified Accessibility edit. Paste temporarily puts your converted selection on the clipboard.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Undo Last Auto-Switch") {
                Toggle("Quick Undo with immediate Backspace (reverts & ignores word)", isOn: Binding(
                    get: { controller.settings.isQuickBackspaceUndoEnabled },
                    set: { controller.settings.isQuickBackspaceUndoEnabled = $0 }
                ))

                Picker("Preset", selection: Binding(
                    get: { controller.settings.undoAutoSwitchHotkey },
                    set: { controller.settings.undoAutoSwitchHotkey = $0 }
                )) {
                    ForEach(UndoAutoSwitchHotkeyPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .disabled(controller.settings.customUndoShortcut != nil)

                ShortcutRecorderRow(
                    label: "Custom Shortcut",
                    slot: .undoAutoSwitch,
                    currentCustom: controller.settings.customUndoShortcut,
                    recorder: controller.shortcutRecorder,
                    onRecord: { controller.settings.customUndoShortcut = $0 },
                    onClear: { controller.settings.customUndoShortcut = nil }
                )
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 4. Per-App Policies Tab

    private var appsTab: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    Menu("+ Add Running App") {
                        let apps = controller.exclusions.runningUserApps()
                        if apps.isEmpty {
                            Text("No other running apps")
                        } else {
                            ForEach(apps, id: \.bundleID) { app in
                                Button("\(app.name) (\(app.bundleID))") {
                                    controller.exclusions.addRule(
                                        bundleIdentifier: app.bundleID,
                                        displayName: app.name,
                                        mode: .autoSwitch
                                    )
                                }
                            }
                        }
                    }
                    .controlSize(.small)

                    Spacer()

                    Button("Reset Defaults") {
                        controller.exclusions.resetToDefaults()
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    TextField("Bundle ID (e.g. com.company.app)", text: $controller.customExclusionBundleID)
                        .textFieldStyle(.roundedBorder)
                    TextField("Label", text: $controller.customExclusionAppName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                    Button("Add") {
                        controller.exclusions.addRule(
                            bundleIdentifier: controller.customExclusionBundleID,
                            displayName: controller.customExclusionAppName,
                            mode: .suspendAutoSwitch
                        )
                        controller.customExclusionBundleID = ""
                        controller.customExclusionAppName = ""
                    }
                    .disabled(controller.customExclusionBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } header: {
                Text("Add Application Rule")
            }

            Section {
                ForEach(controller.exclusions.rules) { rule in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { rule.isEnabled },
                                set: { controller.exclusions.setRuleEnabled(bundleIdentifier: rule.bundleIdentifier, enabled: $0) }
                            )) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(rule.displayName)
                                        .font(.system(size: 12.5, weight: .medium))
                                    Text(rule.bundleIdentifier)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            Picker("", selection: Binding(
                                get: { rule.mode },
                                set: { controller.exclusions.setRuleMode(bundleIdentifier: rule.bundleIdentifier, mode: $0) }
                            )) {
                                ForEach(AppSwitchMode.allCases) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 160)
                            .disabled(!rule.isEnabled)

                            Button(role: .destructive) {
                                controller.exclusions.removeRule(bundleIdentifier: rule.bundleIdentifier)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Remove app policy")
                        }

                        if rule.isEnabled {
                            HStack(spacing: 5) {
                                Text("Allowed:")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                ForEach(controller.visibleLanguages) { lang in
                                    let isAllowed = rule.allowedLanguages?.contains(lang) ?? true
                                    Button {
                                        controller.exclusions.toggleLanguage(
                                            lang,
                                            for: rule.bundleIdentifier,
                                            availablePool: controller.visibleLanguages
                                        )
                                    } label: {
                                        Text(lang.badge)
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(
                                                RoundedRectangle(cornerRadius: 4)
                                                    .fill(isAllowed ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.10))
                                            )
                                            .foregroundStyle(isAllowed ? Color.accentColor : Color.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                if rule.allowedLanguages != nil {
                                    Button("Use All") {
                                        controller.exclusions.setAllowedLanguages(nil, for: rule.bundleIdentifier)
                                    }
                                    .buttonStyle(.link)
                                    .font(.caption2)
                                }
                                Spacer()
                            }
                            .padding(.leading, 22)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Configured Applications (\(controller.exclusions.rules.count))")
            } footer: {
                Text("Use Force EN + Auto-Switch in Terminals to start in English on focus while still auto-switching EN ↔ RU for Gemini/Codex prompts (with Hebrew disabled).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Built-In Security Exclusions") {
                Label {
                    Text("Password managers (Apple Passwords, Keychain Access, 1Password, Bitwarden, KeePassXC, Dashlane, Enpass, LastPass) are always excluded from auto-switching.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.blue)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 5. Dictionary & CLI Tab

    private var dictionaryAndCLITab: some View {
        Form {
            Section {
                HStack(spacing: 6) {
                    TextField("Never auto-switch word or *.suffix (e.g. *.lan)", text: $controller.customWhitelistWord)
                        .textFieldStyle(.roundedBorder)
                    Button("Add") {
                        controller.adaptiveLearner.addPermanentIgnoredWord(controller.customWhitelistWord)
                        controller.customWhitelistWord = ""
                    }
                    .disabled(controller.customWhitelistWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                HStack(spacing: 6) {
                    TextField("Always convert target word (e.g. деплой, митап)", text: $controller.customAlwaysConvertWord)
                        .textFieldStyle(.roundedBorder)
                    Picker("", selection: $controller.customAlwaysConvertLanguage) {
                        ForEach(controller.visibleLanguages) { lang in
                            Text(lang.badge).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 68)
                    Button("Add") {
                        controller.addAlwaysConvertTargetWord()
                    }
                    .disabled(controller.customAlwaysConvertWord.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                }

                let permanentWords = controller.adaptiveLearner.permanentIgnoredWords.sorted()
                ForEach(permanentWords, id: \.self) { word in
                    HStack {
                        Text(word)
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Text("Never switch")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            controller.adaptiveLearner.removePermanentIgnoredWord(word)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                let learnedSuffixes = controller.adaptiveLearner.learnedProtectedSuffixes.sorted()
                ForEach(learnedSuffixes, id: \.self) { suffix in
                    HStack {
                        Text("*.\(suffix)")
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Text("Learned *.suffix")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            controller.adaptiveLearner.removeLearnedProtectedSuffix(suffix)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                let learnedPrefixes = controller.adaptiveLearner.learnedProtectedPrefixes.sorted()
                ForEach(learnedPrefixes, id: \.self) { prefix in
                    HStack {
                        Text("\(prefix)*")
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Text("Learned prefix*")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            controller.adaptiveLearner.removeLearnedProtectedPrefix(prefix)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                let learnedRules = controller.adaptiveLearner.learnedSwitchRules.sorted { $0.key < $1.key }
                ForEach(learnedRules, id: \.key) { token, lang in
                    HStack {
                        Text("\(token) → \(lang.badge)")
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Text("Learned rule")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            controller.adaptiveLearner.removeLearnedSwitchRule(for: token)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                let activeAppMargins = controller.adaptiveLearner.perAppMarginBonus
                    .filter { $0.value > 0.001 }
                    .sorted { $0.key < $1.key }
                ForEach(activeAppMargins, id: \.key) { bundleID, bonus in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(bundleID)
                                .font(.system(.caption, design: .monospaced))
                            Text("Adaptive App Shield (+\(String(format: "%.2f", bonus)))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Reset") {
                            controller.adaptiveLearner.resetPerAppMargin(for: bundleID)
                        }
                        .controlSize(.small)
                    }
                }

                let hasAnyLearned = !permanentWords.isEmpty
                    || !learnedSuffixes.isEmpty
                    || !learnedPrefixes.isEmpty
                    || !learnedRules.isEmpty
                    || !activeAppMargins.isEmpty

                if !controller.sessionIgnoredWords.isEmpty || hasAnyLearned {
                    HStack {
                        if !controller.sessionIgnoredWords.isEmpty {
                            Button("Clear Session Ignores (\(controller.sessionIgnoredWords.count))") {
                                controller.clearSessionIgnoredWords()
                            }
                            .controlSize(.small)
                        }
                        Spacer()
                        if hasAnyLearned {
                            Button("Clear All Learned", role: .destructive) {
                                controller.adaptiveLearner.clearAllLearnedData()
                            }
                            .controlSize(.small)
                        }
                    }
                }
            } header: {
                Text("Adaptive Personal Dictionary")
            } footer: {
                Text("Undoing the same auto-switch twice permanently whitelists that word. Undoing 2+ tokens sharing a suffix (*.ext) or prefix (name*) automatically learns the pattern.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Dotfiles Sync (~/.config/switcher/config.json)") {
                Toggle("Auto-sync config to dotfiles JSON", isOn: Binding(
                    get: { controller.settings.syncDotfilesConfig },
                    set: {
                        controller.settings.syncDotfilesConfig = $0
                        if $0 { _ = controller.exportDotfilesConfig() }
                    }
                ))

                HStack {
                    Text(controller.dotfilesStore.configURL.path)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer()
                    Button("Export") {
                        _ = controller.exportDotfilesConfig()
                    }
                    .controlSize(.small)
                    Button("Import") {
                        _ = controller.importDotfilesConfig()
                    }
                    .controlSize(.small)
                }

                if let msg = controller.dotfilesStatusMessage {
                    Text(msg)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Built-In CLI (SketchyBar / Raycast / Scripts)") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("make install-cli")
                        .font(.system(.caption, design: .monospaced))
                    Text("switcher status --json  |  switcher set en  |  switcher pause  |  switcher doctor")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }
}
