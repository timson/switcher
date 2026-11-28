import SwiftUI
import SwitcherCore

struct PreferencesView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Form {
            permissionsSection
            autoDetectionSection
            retroactiveCorrectionSection
            adaptiveDictionarySection
            hotkeySection
            exclusionsSection
            languagesSection
            dotfilesAndCLISection
            diagnosticsSection
        }
        .formStyle(.grouped)
        .onAppear {
            controller.permissions.refreshStatus()
            controller.refreshInputSources()
            controller.exclusions.refreshFrontmostApp()
        }
        .onDisappear {
            controller.shortcutRecorder.stopRecording()
        }
    }

    // MARK: - Sections

    private var permissionsSection: some View {
        Section("Permissions & Event Tap") {
            HStack {
                Label(
                    controller.isAccessibilityGranted ? "Accessibility Granted" : "Accessibility Not Granted",
                    systemImage: controller.isAccessibilityGranted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill"
                )
                .foregroundStyle(controller.isAccessibilityGranted ? .green : .orange)

                Spacer()

                if !controller.isAccessibilityGranted {
                    Button("Request Access") {
                        controller.requestAccessibilityPermission()
                    }
                    Button("Open Settings") {
                        controller.openAccessibilitySettings()
                    }
                } else {
                    Button("Restart Tap") {
                        controller.restartMonitoring()
                    }
                    .controlSize(.small)
                }
            }

            HStack {
                Text("Keystroke Monitor (CGEventTap)")
                Spacer()
                Text(controller.isMonitoringActive ? "Running" : "Stopped")
                    .foregroundStyle(controller.isMonitoringActive ? .green : .secondary)
                    .font(.system(.body, design: .monospaced))
            }

            Toggle(
                "Launch Switcher at Login",
                isOn: Binding(
                    get: { controller.launchAtLogin },
                    set: { controller.launchAtLogin = $0 }
                )
            )
        }
    }

    private var autoDetectionSection: some View {
        Section("Automatic Language Detection & On-Device AI") {
            Toggle(
                "Automatically detect & switch layout on word boundary",
                isOn: Binding(
                    get: { controller.settings.isAutoSwitchEnabled },
                    set: { controller.settings.isAutoSwitchEnabled = $0 }
                )
            )

            Toggle(
                "On-Device Apple AI & System Dictionaries (NSSpellChecker + NaturalLanguage)",
                isOn: Binding(
                    get: { controller.settings.useOnDeviceAI },
                    set: { controller.settings.useOnDeviceAI = $0 }
                )
            )
            .disabled(!controller.settings.isAutoSwitchEnabled)

            Toggle(
                "Typo Shield (prevents false switches on 1-letter typos like 'teh' or 'helo')",
                isOn: Binding(
                    get: { controller.settings.enableTypoShield },
                    set: { controller.settings.enableTypoShield = $0 }
                )
            )
            .disabled(!controller.settings.isAutoSwitchEnabled || !controller.settings.useOnDeviceAI)

            Toggle(
                "Auto-English in Spotlight, Raycast, Alfred & URL/Search bars",
                isOn: Binding(
                    get: { controller.settings.autoEnglishInLaunchersAndSearch },
                    set: { controller.settings.autoEnglishInLaunchersAndSearch = $0 }
                )
            )

            Toggle(
                "Remember keyboard layout per application",
                isOn: Binding(
                    get: { controller.settings.rememberLayoutPerApp },
                    set: { controller.settings.rememberLayoutPerApp = $0 }
                )
            )

            Toggle(
                "Play subtle sound cue on auto-correction",
                isOn: Binding(
                    get: { controller.settings.playSoundOnAutoCorrect },
                    set: { controller.settings.playSoundOnAutoCorrect = $0 }
                )
            )

            Toggle(
                "Show floating Micro-HUD pill (EN → RU) on layout switch",
                isOn: Binding(
                    get: { controller.settings.showMicroHUD },
                    set: { controller.settings.showMicroHUD = $0 }
                )
            )

            if controller.settings.showMicroHUD {
                HStack {
                    Picker("Micro-HUD Position", selection: Binding(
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

            Picker("Detection Sensitivity", selection: Binding(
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

    private var retroactiveCorrectionSection: some View {
        Section("Retroactive Word Correction & Undo") {
            Toggle(
                "Automatically correct mistyped word on Space / Enter / punctuation",
                isOn: Binding(
                    get: { controller.settings.isRetroactiveAutoCorrectEnabled },
                    set: { controller.settings.isRetroactiveAutoCorrectEnabled = $0 }
                )
            )
            .disabled(!controller.settings.isAutoSwitchEnabled)

            Toggle(
                "Quick Undo with immediate Backspace (reverts word & ignores it this session)",
                isOn: Binding(
                    get: { controller.settings.isQuickBackspaceUndoEnabled },
                    set: { controller.settings.isQuickBackspaceUndoEnabled = $0 }
                )
            )

            Picker("Convert Last Word Preset", selection: Binding(
                get: { controller.settings.convertLastWordHotkey },
                set: { controller.settings.convertLastWordHotkey = $0 }
            )) {
                ForEach(ConvertLastWordHotkeyPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .disabled(controller.settings.customConvertShortcut != nil)

            ShortcutRecorderRow(
                label: "Custom Convert Shortcut",
                slot: .convertLastWord,
                currentCustom: controller.settings.customConvertShortcut,
                recorder: controller.shortcutRecorder,
                onRecord: { controller.settings.customConvertShortcut = $0 },
                onClear: { controller.settings.customConvertShortcut = nil }
            )

            Picker("Undo Auto-Switch Preset", selection: Binding(
                get: { controller.settings.undoAutoSwitchHotkey },
                set: { controller.settings.undoAutoSwitchHotkey = $0 }
            )) {
                ForEach(UndoAutoSwitchHotkeyPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .disabled(controller.settings.customUndoShortcut != nil)

            ShortcutRecorderRow(
                label: "Custom Undo Shortcut",
                slot: .undoAutoSwitch,
                currentCustom: controller.settings.customUndoShortcut,
                recorder: controller.shortcutRecorder,
                onRecord: { controller.settings.customUndoShortcut = $0 },
                onClear: { controller.settings.customUndoShortcut = nil }
            )

            Picker("Text Injection Method", selection: Binding(
                get: { controller.settings.textInjectionMethod },
                set: { controller.settings.textInjectionMethod = $0 }
            )) {
                ForEach(TextInjectionMethod.allCases) { method in
                    Text(method.title).tag(method)
                }
            }

            if !controller.sessionIgnoredWords.isEmpty {
                HStack {
                    Text("Session ignored words: \(controller.sessionIgnoredWords.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Session Ignores") {
                        controller.clearSessionIgnoredWords()
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private var adaptiveDictionarySection: some View {
        Section("Adaptive Personal Dictionary (100% Local)") {
            HStack(spacing: 6) {
                TextField("Never auto-switch word (name, brand, slang)", text: $controller.customWhitelistWord)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    controller.adaptiveLearner.addPermanentIgnoredWord(controller.customWhitelistWord)
                    controller.customWhitelistWord = ""
                }
                .disabled(controller.customWhitelistWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            let permanentWords = controller.adaptiveLearner.permanentIgnoredWords.sorted()
            if !permanentWords.isEmpty {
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
            }

            let learnedRules = controller.adaptiveLearner.learnedSwitchRules.sorted { $0.key < $1.key }
            if !learnedRules.isEmpty {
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
            }

            if !permanentWords.isEmpty || !learnedRules.isEmpty {
                HStack {
                    Spacer()
                    Button("Clear All Learned Data", role: .destructive) {
                        controller.adaptiveLearner.clearAllLearnedData()
                    }
                    .controlSize(.small)
                }
            }

            Text("Undoing the same auto-switch twice automatically teaches Switcher never to switch that word. Manually converting the same word twice teaches Switcher to auto-switch it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var hotkeySection: some View {
        Section("Manual Layout Cycling Hotkey") {
            Picker("Cycle Hotkey Preset", selection: Binding(
                get: { controller.settings.cycleHotkey },
                set: { controller.settings.cycleHotkey = $0 }
            )) {
                ForEach(CycleHotkeyPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .disabled(controller.settings.customCycleShortcut != nil)

            ShortcutRecorderRow(
                label: "Custom Cycle Shortcut",
                slot: .cycleLayout,
                currentCustom: controller.settings.customCycleShortcut,
                recorder: controller.shortcutRecorder,
                onRecord: { controller.settings.customCycleShortcut = $0 },
                onClear: { controller.settings.customCycleShortcut = nil }
            )

            if controller.settings.customCycleShortcut == nil && controller.settings.cycleHotkey == .doubleTapShift {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Double-Tap Window")
                        Spacer()
                        Text("\(Int(controller.settings.doubleTapIntervalMs)) ms")
                            .font(.system(.body, design: .monospaced))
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

            Text("Combo hotkeys are intercepted via CGEventTap so no stray space or macOS HUD delay occurs.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var exclusionsSection: some View {
        Section("Per-Application Policies (Mode & Allowed Languages)") {
            ForEach(controller.exclusions.rules) { rule in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Toggle(isOn: Binding(
                            get: { rule.isEnabled },
                            set: { controller.exclusions.setRuleEnabled(bundleIdentifier: rule.bundleIdentifier, enabled: $0) }
                        )) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(rule.displayName)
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
                        .frame(width: 145)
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
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 6)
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
                                Button("All") {
                                    controller.exclusions.setAllowedLanguages(nil, for: rule.bundleIdentifier)
                                }
                                .buttonStyle(.link)
                                .font(.caption2)
                            }
                            Spacer()
                        }
                    }
                }
                .padding(.vertical, 2)
            }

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

            Text("Set each app's mode (Auto-Switch, Suspend, or Force EN on Focus) and restrict allowed languages per app (e.g., disable Hebrew in Terminal & IDEs).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var languagesSection: some View {
        Section("Languages (Manual Cycle vs. Auto-Switch)") {
            ForEach(controller.visibleLanguages) { language in
                let installed = controller.inputSources.sourcesByLanguage[language] ?? []

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Text(language.badge)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.15)))
                            Text("\(language.displayName) (\(language.nativeName))")
                        }

                        Spacer()

                        if installed.isEmpty {
                            Text("Not in macOS")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }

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
                        Picker("Preferred \(language.displayName) Layout", selection: Binding(
                            get: { controller.settings.preferredSourceID(for: language) ?? installed.first?.id ?? "" },
                            set: { controller.settings.setPreferredSourceID($0, for: language) }
                        )) {
                            ForEach(installed) { source in
                                Text(source.localizedName).tag(source.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .font(.caption)
                    } else if let single = installed.first {
                        Text("Source: \(single.localizedName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }

            HStack {
                Button("Refresh Input Sources") {
                    controller.refreshInputSources()
                }
                Spacer()
                Button("Open macOS Keyboard Settings") {
                    controller.openKeyboardInputSourcesSettings()
                }
            }

            Text("Additional macOS layouts (Ukrainian, Arabic, German, French, Spanish, Polish) appear automatically once enabled in macOS Keyboard Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var dotfilesAndCLISection: some View {
        Section("Dotfiles Sync & CLI Integration") {
            Toggle(
                "Auto-sync config to ~/.config/switcher/config.json",
                isOn: Binding(
                    get: { controller.settings.syncDotfilesConfig },
                    set: {
                        controller.settings.syncDotfilesConfig = $0
                        if $0 { _ = controller.exportDotfilesConfig() }
                    }
                )
            )

            Text(controller.dotfilesStore.configURL.path)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            HStack(spacing: 8) {
                Button("Export Now") {
                    _ = controller.exportDotfilesConfig()
                }
                Button("Import Now") {
                    _ = controller.importDotfilesConfig()
                }
                Spacer()
            }

            if let msg = controller.dotfilesStatusMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("CLI commands (install via `make install-cli`): `switcher status --json`, `switcher set en`, `switcher cycle`, `switcher pause`, `switcher doctor`, `switcher config export`.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var diagnosticsSection: some View {
        Section("Diagnostics & Privacy") {
            Toggle(
                "Show Live Detection Inspector in Menu Bar",
                isOn: Binding(
                    get: { controller.settings.showBufferDiagnostics },
                    set: { controller.settings.showBufferDiagnostics = $0 }
                )
            )

            Text("All language detection and text conversion run 100% offline in memory. Password boxes (IsSecureEventInputEnabled) are strictly ignored and never buffered, logged, or modified.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
