import Foundation
import AppKit
import ApplicationServices
import NaturalLanguage
import SwitcherCore

/// Synchronous command-line interface embedded directly in the `Switcher` executable
/// for integration with SketchyBar, Raycast scripts, Hammerspoon, tmux, and dotfiles workflows.
@MainActor
enum SwitcherCLI {
    // Keep the CLI's preference domain stable when invoked via a symlink
    // or a raw SwiftPM executable without a bundle identifier.
    private static let defaults = DotfilesConfigStore.applicationDefaults

    static let appVersion: String = {
        // Invoking ~/.local/bin/switcher makes Bundle.main point at ~/.local/bin.
        // Resolve the link before finding the enclosing .app or SwiftPM resources.
        let directory = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
            ?? Bundle.main.bundleURL
        let appURL = directory.deletingLastPathComponent().deletingLastPathComponent()
        if appURL.pathExtension == "app",
           let app = Bundle(url: appURL), app.bundleIdentifier == "com.switcher.app",
           let version = app.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            return version
        }
        // A bare SwiftPM build has a resource bundle next to the executable.
        // Bundle.module would trap if someone copied the executable alone.
        let resources = directory.appendingPathComponent("Switcher_Switcher.bundle")
        guard let url = Bundle(url: resources)?.url(forResource: "VERSION", withExtension: nil),
              let version = try? String(contentsOf: url, encoding: .utf8) else { return "unknown" }
        return version.trimmingCharacters(in: .whitespacesAndNewlines)
    }()

    static func run(arguments: [String]) -> Int32 {
        let command = SwitcherCLICommand.parse(arguments: arguments)

        switch command {
        case .help:
            printUsage()
            return 0

        case .version:
            print("Switcher \(appVersion)")
            return 0

        case .invalid(let message):
            fputs("Error: \(message)\n", stderr)
            return 2

        case .status(let asJSON):
            return runStatus(asJSON: asJSON)

        case .setLanguage(let lang):
            return runSetLanguage(lang)

        case .cycle:
            return runCycle()

        case .pause:
            return runSetPaused(true)

        case .resume:
            return runSetPaused(false)

        case .togglePause:
            let settings = AppSettings(defaults: defaults)
            return runSetPaused(!settings.isPaused)

        case .doctor:
            return runDoctor()

        case .configPath:
            print(DotfilesConfigStore().configURL.path)
            return 0

        case .configExport(let customPath):
            return runConfigExport(customPath: customPath)

        case .configImport(let customPath):
            return runConfigImport(customPath: customPath)
        }
    }

    // MARK: - Subcommands

    private static func runStatus(asJSON: Bool) -> Int32 {
        let inputSources = InputSourceManager()
        let settings = AppSettings(defaults: defaults)
        let exclusions = AppExclusionManager(defaults: defaults)
        let isRunning = isSwitcherMenuBarRunning()
        let axGranted = AXIsProcessTrusted()

        let layoutBadge = inputSources.currentLanguage?.badge ?? "--"
        let sourceName = inputSources.currentSource?.localizedName ?? "Unknown"
        let sourceID = inputSources.currentSource?.id ?? ""

        if asJSON {
            struct StatusPayload: Encodable {
                let version: String
                let layout: String
                let sourceName: String
                let sourceID: String
                let paused: Bool
                let autoSwitchEnabled: Bool
                let autoSwitchLanguages: [String]
                let cycleLanguages: [String]
                let accessibilityGranted: Bool
                let menuBarAppRunning: Bool
                let frontmostApp: String?
                let frontmostMode: String
                let dotfilesPath: String
            }

            let payload = StatusPayload(
                version: appVersion,
                layout: layoutBadge,
                sourceName: sourceName,
                sourceID: sourceID,
                paused: settings.isPaused,
                autoSwitchEnabled: settings.isAutoSwitchEnabled,
                autoSwitchLanguages: settings.autoSwitchLanguages.map(\.rawValue),
                cycleLanguages: settings.cycleLanguages.map(\.rawValue),
                accessibilityGranted: axGranted,
                menuBarAppRunning: isRunning,
                frontmostApp: exclusions.frontmostAppName,
                frontmostMode: exclusions.frontmostSwitchMode.rawValue,
                dotfilesPath: DotfilesConfigStore().configURL.path
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(payload), let text = String(data: data, encoding: .utf8) {
                print(text)
                return 0
            }
            return 1
        }

        print("Layout:        \(layoutBadge) (\(sourceName))")
        print("State:         \(settings.isPaused ? "Paused" : (settings.isAutoSwitchEnabled ? "Active" : "Manual Only"))")
        print("Auto-Switch:   \(settings.autoSwitchLanguages.map(\.badge).joined(separator: " ↔ "))")
        print("Cycle Pool:    \(settings.cycleLanguages.map(\.badge).joined(separator: " → "))")
        print("Frontmost App: \(exclusions.frontmostAppName ?? "Unknown") [\(exclusions.frontmostSwitchMode.title)]")
        print("Menu Bar App:  \(isRunning ? "Running" : "Not Running")")
        print("Accessibility: \(axGranted ? "Granted" : "Not Granted (for this CLI host)")")
        return 0
    }

    private static func runSetLanguage(_ language: SupportedLanguage) -> Int32 {
        let inputSources = InputSourceManager()
        let settings = AppSettings(defaults: defaults)
        let preferred = settings.preferredSourceID(for: language)

        if inputSources.selectLanguage(language, preferredSourceID: preferred) {
            print(language.badge)
            return 0
        } else {
            fputs("Error: \(inputSources.lastSwitchError ?? "Unable to switch to \(language.displayName)")\n", stderr)
            return 1
        }
    }

    private static func runCycle() -> Int32 {
        let inputSources = InputSourceManager()
        let settings = AppSettings(defaults: defaults)
        let exclusions = AppExclusionManager(defaults: defaults)
        let pool = exclusions.effectiveCycleLanguages(
            globalCycle: settings.cycleLanguages,
            installed: inputSources.installedSupportedLanguages
        )
        if let next = inputSources.cycleToNextLanguage(
            allowedLanguages: pool,
            preferredSourceIDs: settings.preferredSourceIDs
        ) {
            print(next.badge)
            return 0
        } else {
            fputs("Error: \(inputSources.lastSwitchError ?? "Unable to cycle layout")\n", stderr)
            return 1
        }
    }

    private static func runSetPaused(_ paused: Bool) -> Int32 {
        let settings = AppSettings(defaults: defaults)
        settings.isPaused = paused
        let note = paused ? SwitcherIPCNotification.pause : SwitcherIPCNotification.resume
        DistributedNotificationCenter.default().postNotificationName(note, object: nil, userInfo: nil, deliverImmediately: true)
        print(paused ? "paused" : "active")
        return 0
    }

    private static func runDoctor() -> Int32 {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let inputSources = InputSourceManager()
        let settings = AppSettings(defaults: defaults)
        let exclusions = AppExclusionManager(defaults: defaults)
        let store = DotfilesConfigStore()
        let spellLangs = Set(NSSpellChecker.shared.availableLanguages)
        let enEmbedding = NLEmbedding.wordEmbedding(for: .english) != nil

        print("Switcher Doctor (v\(appVersion))")
        print("----------------------------------------")
        print("macOS:              \(osVersion)")
        print("Menu Bar Running:   \(isSwitcherMenuBarRunning() ? "yes" : "no")")
        print("CLI Process AX:     \(AXIsProcessTrusted() ? "trusted" : "not trusted (normal when invoked from Terminal)")")
        print("Active Layout:      \(inputSources.currentLanguage?.badge ?? "--") (\(inputSources.currentSource?.localizedName ?? "Unknown"))")
        print("Installed Layouts:  \(inputSources.installedSupportedLanguages.map(\.badge).joined(separator: ", "))")
        print("Cycle Languages:    \(settings.cycleLanguages.map(\.badge).joined(separator: ", "))")
        print("Auto-Switch Langs:  \(settings.autoSwitchLanguages.map(\.badge).joined(separator: ", "))")
        print("App Policies:       \(exclusions.rules.count) rules")
        print("Apple Spell Dicts:  EN=\(spellLangs.contains("en")), RU=\(spellLangs.contains("ru")), HE=\(spellLangs.contains("he")), UK=\(spellLangs.contains("uk"))")
        print("Apple NLEmbedding:  EN=\(enEmbedding)")
        print("Dotfiles Config:    \(store.configURL.path) (\(store.exists ? "exists" : "not created yet"))")
        print("Dotfiles Auto-Sync: \(settings.syncDotfilesConfig ? "enabled" : "disabled")")
        return 0
    }

    private static func runConfigExport(customPath: String?) -> Int32 {
        let url = customPath.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        let store = DotfilesConfigStore(configURL: url)
        let snapshot = DotfilesConfigStore.capture(
            settings: AppSettings(defaults: defaults),
            exclusions: AppExclusionManager(defaults: defaults),
            adaptiveLearner: AdaptiveLearningStore(defaults: defaults)
        )
        do {
            try store.write(snapshot)
            print("Exported config to \(store.configURL.path)")
            return 0
        } catch {
            fputs("Error exporting config: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }

    private static func runConfigImport(customPath: String?) -> Int32 {
        let url = customPath.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        let store = DotfilesConfigStore(configURL: url)
        do {
            let loaded = try store.read()
            let settings = AppSettings(defaults: defaults)
            let running = isSwitcherMenuBarRunning()
            let synced = DotfilesConfigStore()
            if !running && settings.syncDotfilesConfig && store.configURL.standardizedFileURL != synced.configURL.standardizedFileURL {
                // Otherwise the next launch would restore the previous synced file.
                try synced.write(loaded)
            }
            DotfilesConfigStore.apply(
                loaded,
                to: settings,
                exclusions: AppExclusionManager(defaults: defaults),
                adaptiveLearner: AdaptiveLearningStore(defaults: defaults)
            )
            if running {
                let revision = try DotfilesConfigStore.stageCLIImport(loaded, defaults: defaults)
                DistributedNotificationCenter.default().postNotificationName(
                    SwitcherIPCNotification.reloadConfig,
                    object: revision,
                    userInfo: nil,
                    deliverImmediately: true
                )
            }
            print("Imported config from \(store.configURL.path)")
            return 0
        } catch {
            fputs("Error importing config: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }

    private static func isSwitcherMenuBarRunning() -> Bool {
        let myPID = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.switcher.app" && $0.processIdentifier != myPID
        }
    }

    private static func printUsage() {
        print("""
        Switcher v\(appVersion) — Native macOS Keyboard Layout Switcher CLI

        USAGE:
          switcher status [--json]            Show current layout, state, and frontmost app policy
          switcher set <lang>                 Switch layout immediately (en, ru, he, uk, ar, de, fr, es, pl)
          switcher cycle                      Cycle to the next allowed layout
          switcher pause | resume | toggle    Pause or resume automatic switching in running app
          switcher doctor                     Run diagnostics (TIS layouts, Apple ML, dotfiles, status)
          switcher config path                Print dotfiles config path (~/.config/switcher/config.json)
          switcher config export [file]       Export settings, app policies & personal dictionary to JSON
          switcher config import [file]       Import JSON config and notify running Switcher.app
          switcher version                    Show version
        """)
    }
}
