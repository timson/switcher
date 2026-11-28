import AppKit
import SwiftUI
import SwitcherCore

/// Lightweight, non-focus-stealing floating pill (`EN → RU`) displayed briefly (~420ms)
/// when Switcher changes keyboard layouts, avoiding macOS's slow native input-switcher HUD.
@MainActor
final class MicroHUDController {
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?

    init() {}

    func show(
        from previousLanguage: SupportedLanguage?,
        to targetLanguage: SupportedLanguage,
        subtitle: String? = nil,
        showFlags: Bool = false,
        position: MicroHUDPosition = .topCenter
    ) {
        let targetText = targetLanguage.formattedBadge(showFlag: showFlags)
        let title: String
        if let previousLanguage, previousLanguage != targetLanguage {
            title = "\(previousLanguage.formattedBadge(showFlag: showFlags)) → \(targetText)"
        } else {
            title = targetText
        }
        show(title: title, subtitle: subtitle, position: position)
    }

    func show(
        title: String,
        subtitle: String? = nil,
        position: MicroHUDPosition = .topCenter
    ) {
        dismissTask?.cancel()

        let hudView = MicroHUDPillView(title: title, subtitle: subtitle)
        let hostingView = NSHostingView(rootView: hudView)
        let fittingSize = hostingView.fittingSize
        let panelSize = NSSize(
            width: max(84, ceil(fittingSize.width)),
            height: max(32, ceil(fittingSize.height))
        )

        let hudPanel = ensurePanel()
        hudPanel.contentView = hostingView
        hudPanel.setContentSize(panelSize)

        let origin = computeOrigin(for: panelSize, position: position)
        hudPanel.setFrameOrigin(origin)
        hudPanel.alphaValue = 1.0
        hudPanel.orderFrontRegardless()

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 420_000_000) // 420 ms visible
            guard let self, !Task.isCancelled, let panel = self.panel else { return }

            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                panel.animator().alphaValue = 0.0
            }, completionHandler: { [weak panel] in
                Task { @MainActor in
                    if let panel, panel.alphaValue <= 0.01 {
                        panel.orderOut(nil)
                    }
                }
            })
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel {
            return panel
        }

        let created = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 110, height: 34),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isFloatingPanel = true
        created.level = .statusBar
        created.hidesOnDeactivate = false
        created.ignoresMouseEvents = true
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        self.panel = created
        return created
    }

    private func computeOrigin(for size: NSSize, position: MicroHUDPosition) -> NSPoint {
        let mouseLocation = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen = activeScreen else {
            return NSPoint(x: 200, y: 200)
        }

        let visible = screen.visibleFrame
        switch position {
        case .topCenter:
            let x = visible.midX - (size.width / 2.0)
            let y = visible.maxY - size.height - 14.0
            return NSPoint(x: round(x), y: round(y))

        case .nearCursor:
            let rawX = mouseLocation.x + 16.0
            let rawY = mouseLocation.y - size.height - 16.0
            let clampedX = min(max(rawX, visible.minX + 8.0), visible.maxX - size.width - 8.0)
            let clampedY = min(max(rawY, visible.minY + 8.0), visible.maxY - size.height - 8.0)
            return NSPoint(x: round(clampedX), y: round(clampedY))
        }
    }
}

private struct MicroHUDPillView: View {
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(.primary)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule()
                        .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                )
        )
    }
}
