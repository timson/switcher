import SwiftUI
import AppKit
import SwitcherCore

/// Entry point supporting both normal menu-bar GUI launch and lightweight CLI mode
/// (`switcher status`, `switcher set en`, `switcher pause`, `switcher doctor`, `switcher config ...`).
@main
enum SwitcherEntryPoint {
    @MainActor
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        // The lowercase command installed by Make/Homebrew is always a CLI.
        let installedCLI = Bundle.main.executableURL?.lastPathComponent == "switcher"
        if installedCLI || SwitcherCLICommand.isCLIInvocation(arguments: args) {
            let code = SwitcherCLI.run(arguments: args)
            Darwin.exit(code)
        }
        SwitcherApp.main()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure Switcher runs strictly as a menu bar agent with no Dock icon,
        // even when launched directly via `swift run` without an Info.plist bundle.
        NSApp.setActivationPolicy(.accessory)
    }
}

struct SwitcherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var controller = AppController()

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(controller: controller)
        } label: {
            menuBarLabel
        }
        .menuBarExtraStyle(.window)

        Window("Switcher Preferences", id: "preferences") {
            PreferencesView(controller: controller)
                .frame(minWidth: 660, idealWidth: 720, maxWidth: 860, minHeight: 500, idealHeight: 560)
        }
        .windowResizability(.contentMinSize)
    }

    @ViewBuilder
    private var menuBarLabel: some View {
        HStack(spacing: 3) {
            if !controller.isAccessibilityGranted {
                Image(systemName: "exclamationmark.triangle.fill")
            } else if controller.isSecureInputActive {
                Image(systemName: "lock.fill")
            } else if controller.settings.isPaused {
                Image(systemName: "pause.circle")
            }

            Text(controller.menuBarBadge)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
        }
    }
}
