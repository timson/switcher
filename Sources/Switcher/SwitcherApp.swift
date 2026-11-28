import SwiftUI
import AppKit
import SwitcherCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure Switcher runs strictly as a menu bar agent with no Dock icon,
        // even when launched directly via `swift run` without an Info.plist bundle.
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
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
                .frame(minWidth: 500, idealWidth: 520, maxWidth: 600, minHeight: 540, idealHeight: 620)
        }
        .windowResizability(.contentSize)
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
