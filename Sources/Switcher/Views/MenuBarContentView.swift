import SwiftUI
import AppKit
import SwitcherCore

struct MenuBarContentView: View {
    @ObservedObject var controller: AppController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            if !controller.isAccessibilityGranted {
                OnboardingBannerView(
                    onRequestPermission: { controller.requestAccessibilityPermission() },
                    onOpenSettings: {
                        dismissMenuBarPopover()
                        controller.openAccessibilitySettings()
                    }
                )
            }

            layoutSwitcherSection

            Divider()

            controlsSection

            if controller.settings.showBufferDiagnostics {
                Divider()
                BufferDiagnosticsSectionView(
                    diagnostics: controller.diagnostics,
                    isSecureInputActive: controller.isSecureInputActive,
                    onClear: { controller.clearDiagnostics() }
                )
            }

            if let error = controller.statusError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            footerSection
        }
        .padding(14)
        .frame(width: 310)
        .onAppear {
            controller.setMenuBarPopoverVisible(true)
        }
        .onDisappear {
            controller.setMenuBarPopoverVisible(false)
        }
    }

    // MARK: - Sections

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Switcher")
                        .font(.system(size: 14, weight: .semibold))
                    statusPill
                }
                Text(controller.currentSourceName)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text(controller.menuBarBadge)
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.accentColor.opacity(0.16))
                )
                .foregroundStyle(Color.accentColor)
        }
    }

    private var statusPill: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
            Text(statusText)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(Color.secondary.opacity(0.12)))
    }

    private var statusColor: Color {
        if !controller.isAccessibilityGranted { return .orange }
        if controller.isSecureInputActive { return .blue }
        if controller.isPaused { return .yellow }
        if controller.frontmostSwitchMode == .forceEnglishWithAutoSwitch { return .teal }
        if controller.frontmostSwitchMode == .forceEnglishOnFocus { return .indigo }
        if controller.isFrontmostAppExcluded { return .gray }
        return controller.isMonitoringActive ? .green : .red
    }

    private var statusText: String {
        if !controller.isAccessibilityGranted { return "No Access" }
        if controller.isSecureInputActive { return "Secure Input" }
        if controller.isPaused { return "Paused" }
        if controller.frontmostSwitchMode == .forceEnglishWithAutoSwitch { return "EN + Auto" }
        if controller.frontmostSwitchMode == .forceEnglishOnFocus { return "Force EN" }
        if controller.isFrontmostAppExcluded { return "Suspended" }
        return controller.isMonitoringActive ? "Active" : "Stopped"
    }

    private var layoutSwitcherSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(controller.visibleLanguages) { language in
                    let isSelected = controller.currentLanguage == language
                    let isInstalled = !(controller.inputSources.sourcesByLanguage[language] ?? []).isEmpty
                    let isAllowedHere = controller.isLanguageAllowedInFrontmostApp(language)

                    Button {
                        controller.selectLanguage(language)
                    } label: {
                        VStack(spacing: 2) {
                            Text(language.formattedBadge(showFlag: controller.settings.showLanguageFlags))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                            Text(language.nativeName)
                                .font(.system(size: 10))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.12))
                        )
                        .foregroundStyle(isSelected ? Color.white : (isInstalled ? Color.primary : Color.secondary))
                        .opacity(isInstalled ? (isAllowedHere ? 1.0 : 0.45) : 0.35)
                    }
                    .buttonStyle(.plain)
                    .help(
                        !isInstalled
                            ? "\(language.displayName) layout is not enabled in macOS Keyboard Settings"
                            : (isAllowedHere ? "Switch to \(language.displayName)" : "\(language.displayName) is disabled for \(controller.frontmostAppName ?? "this app")")
                    )
                }
            }

            Button {
                controller.cycleLanguage()
            } label: {
                HStack {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text("Cycle Layout")
                    Spacer()
                    Text(controller.settings.effectiveCycleHotkeyLabel)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.09)))
            }
            .buttonStyle(.plain)
        }
    }

    private var controlsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(controller.isPaused ? "Auto-Switching Paused" : "Auto-Switching Active")
                        .font(.system(size: 12, weight: .medium))
                    Text(autoSwitchSubtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { !controller.isPaused },
                    set: { controller.isPaused = !$0 }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
            }

            if let appName = controller.frontmostAppName {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(appName)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        Menu {
                            ForEach(AppSwitchMode.allCases) { mode in
                                Button {
                                    controller.setFrontmostAppMode(mode)
                                } label: {
                                    HStack {
                                        Text(mode.title)
                                        if controller.frontmostSwitchMode == mode {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            Text(controller.frontmostSwitchMode.shortBadge)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    HStack(spacing: 4) {
                        Text("Languages:")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        ForEach(controller.visibleLanguages) { lang in
                            let allowed = controller.isLanguageAllowedInFrontmostApp(lang)
                            Button {
                                controller.toggleLanguageForFrontmostApp(lang)
                            } label: {
                                Text(lang.badge)
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(allowed ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.10))
                                    )
                                    .foregroundStyle(allowed ? Color.accentColor : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(allowed ? "Disable \(lang.displayName) in \(appName)" : "Allow \(lang.displayName) in \(appName)")
                        }
                        Spacer()
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
            }

            if controller.canUndoLastAutoSwitch {
                HStack(spacing: 6) {
                    Button {
                        controller.undoLastAutoSwitch(viaImmediateBackspace: false)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .foregroundStyle(Color.accentColor)
                            Text("Undo")
                                .font(.system(size: 11, weight: .medium))
                            Spacer()
                            Text(controller.settings.effectiveUndoHotkeyLabel)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.14)))
                    }
                    .buttonStyle(.plain)

                    Button {
                        controller.permanentlyIgnoreLastAutoCorrectedWord()
                    } label: {
                        Text("Always Ignore")
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .help("Undo and permanently whitelist this word so it never auto-switches again")
                }
            }
        }
    }

    private var autoSwitchSubtitle: String {
        if controller.isPaused {
            return "Paused (manual hotkeys still work)"
        }
        if !controller.settings.isAutoSwitchEnabled {
            return "Auto-detect disabled in Preferences"
        }
        if controller.frontmostSwitchMode == .forceEnglishOnFocus, let appName = controller.frontmostAppName {
            return "Force EN in \(appName) (auto-switch paused)"
        }
        if controller.isFrontmostAppExcluded, let appName = controller.frontmostAppName {
            return "Suspended in \(appName)"
        }
        let autoBadges = controller.settings.autoSwitchLanguages.map(\.badge).joined(separator: " ↔ ")
        if controller.settings.isRetroactiveAutoCorrectEnabled {
            return "Auto-correct (\(autoBadges)) · \(controller.settings.effectiveConvertHotkeyLabel)"
        }
        return "Auto-switch (\(autoBadges))"
    }

    private var footerSection: some View {
        HStack {
            Button {
                openPreferencesWindow()
            } label: {
                Label("Preferences...", systemImage: "gearshape")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(",", modifiers: .command)

            Spacer()

            Button {
                NSApp.terminate(nil)
            } label: {
                Text("Quit")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q", modifiers: .command)
        }
    }

    // MARK: - Window Actions

    @MainActor
    private func dismissMenuBarPopover() {
        let popoverWindow = NSApp.windows.first { window in
            window.isVisible
                && window.title != "Switcher Preferences"
                && String(describing: type(of: window)).contains("MenuBarExtra")
        } ?? NSApp.keyWindow

        controller.setMenuBarPopoverVisible(false)
        dismiss()
        if let popoverWindow, popoverWindow.title != "Switcher Preferences" {
            popoverWindow.orderOut(nil)
        }
    }

    @MainActor
    private func openPreferencesWindow() {
        dismissMenuBarPopover()
        openWindow(id: "preferences")
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            if let preferencesWindow = NSApp.windows.first(where: { $0.title == "Switcher Preferences" }) {
                preferencesWindow.makeKeyAndOrderFront(nil)
            }
        }
    }
}

private struct BufferDiagnosticsSectionView: View {
    @ObservedObject var diagnostics: DiagnosticsStore
    let isSecureInputActive: Bool
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Live Detection Inspector")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                if diagnostics.autoSwitchCount > 0 {
                    Text("(\(diagnostics.autoSwitchCount) switches)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !diagnostics.recentCommittedWords.isEmpty
                    || !diagnostics.currentWordBuffer.isEmpty
                    || diagnostics.lastDetectionDecision != nil {
                    Button("Clear", action: onClear)
                        .buttonStyle(.link)
                        .font(.system(size: 10))
                }
            }

            if isSecureInputActive {
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.blue)
                    Text("Secure input field active — strictly ignored")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.blue.opacity(0.10)))
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Buffer:")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(diagnostics.currentWordBuffer.isEmpty ? "—" : diagnostics.currentWordBuffer)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.head)
                    }

                    if let summary = diagnostics.lastAutoSwitchSummary {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.accentColor)
                            Text(summary)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.12)))
                    }

                    if let decision = diagnostics.lastDetectionDecision, !decision.candidates.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(decision.candidates, id: \.language) { cand in
                                HStack(spacing: 4) {
                                    Text(cand.language.badge)
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(cand.language == decision.targetLanguage ? Color.accentColor : Color.secondary)
                                    Text(cand.projectedText)
                                        .font(.system(size: 10, design: .monospaced))
                                        .lineLimit(1)
                                    Spacer()
                                    if cand.isDictionaryMatch {
                                        Text("DICT")
                                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.green)
                                    } else if cand.isSystemDictionaryMatch {
                                        Text("SYS")
                                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.teal)
                                    } else if cand.isTypoProtected {
                                        Text("TYPO")
                                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.blue)
                                    } else if !cand.isStructurallyValid {
                                        Text("INV")
                                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.orange)
                                    }
                                    if cand.mlConfidence >= 0.60 {
                                        Text("ML")
                                            .font(.system(size: 8, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.purple)
                                    }
                                    Text(String(format: "%.2f", cand.score))
                                        .font(.system(size: 9, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            HStack {
                                if case .keepCurrent(let reason) = decision.action {
                                    Text(reason)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                } else {
                                    Text("Switch suggested")
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(Color.accentColor)
                                }
                                Spacer()
                                Text(String(format: "%.2f ms decision", diagnostics.decisionTimeMs ?? decision.evaluationTimeMs))
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 1)
                            if let elapsed = diagnostics.editTimeMs {
                                Text(String(format: "%.1f ms edit", elapsed))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.top, 2)
                    } else if let latest = diagnostics.recentCommittedWords.first {
                        HStack(spacing: 4) {
                            Text("Last:")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Text(latest.text)
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                            Spacer()
                            Text("\(latest.activeLanguage?.badge ?? "--") · \(latest.reason.rawValue)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
            }
        }
    }
}
