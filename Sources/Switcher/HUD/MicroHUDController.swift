import AppKit
import ApplicationServices
import SwiftUI
import SwitcherCore

/// Lightweight, non-focus-stealing floating pill (`EN → RU`) displayed briefly (~450ms)
/// when Switcher changes keyboard layouts, avoiding macOS's slow native input-switcher HUD.
/// Supports positioning at the exact text caret (`AXBoundsForRangeAttribute`), top-center, or near mouse cursor.
@MainActor
final class MicroHUDController {
    private var panel: NSPanel?
    private var hostingView: NSHostingView<MicroHUDPillView>?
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
        let host: NSHostingView<MicroHUDPillView>
        if let existing = self.hostingView {
            existing.rootView = hudView
            host = existing
        } else {
            let created = NSHostingView(rootView: hudView)
            self.hostingView = created
            host = created
        }
        let fittingSize = host.fittingSize
        let panelSize = NSSize(
            width: max(84, ceil(fittingSize.width)),
            height: max(32, ceil(fittingSize.height))
        )

        let hudPanel = ensurePanel()
        if hudPanel.contentView !== host {
            hudPanel.contentView = host
        }
        hudPanel.setContentSize(panelSize)

        let origin = computeOrigin(for: panelSize, position: position)
        hudPanel.setFrameOrigin(origin)
        hudPanel.alphaValue = 1.0
        hudPanel.orderFrontRegardless()

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 460_000_000) // 460 ms visible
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

    /// Immediately hides the HUD when the user starts typing so it never obscures text at the caret.
    func dismissImmediately() {
        dismissTask?.cancel()
        dismissTask = nil
        guard let panel, panel.isVisible else { return }
        panel.alphaValue = 0.0
        panel.orderOut(nil)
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
        case .atTextCaret:
            if let caretRectAppKit = queryFocusedTextCaretRect() {
                let caretScreen = NSScreen.screens.first(where: { $0.frame.intersects(caretRectAppKit) }) ?? screen
                let bounds = caretScreen.visibleFrame
                let rawX = caretRectAppKit.minX
                // Place just above the caret (or below if near the top edge of the screen).
                var rawY = caretRectAppKit.maxY + 8.0
                if rawY + size.height > bounds.maxY - 6.0 {
                    rawY = caretRectAppKit.minY - size.height - 8.0
                }
                let clampedX = min(max(rawX, bounds.minX + 8.0), bounds.maxX - size.width - 8.0)
                let clampedY = min(max(rawY, bounds.minY + 8.0), bounds.maxY - size.height - 8.0)
                return NSPoint(x: round(clampedX), y: round(clampedY))
            }
            // Fallback to top-center when focused app (e.g. VS Code canvas) doesn't expose AX caret bounds.
            let x = visible.midX - (size.width / 2.0)
            let y = visible.maxY - size.height - 14.0
            return NSPoint(x: round(x), y: round(y))

        case .topCenter:
            let x = visible.midX - (size.width / 2.0)
            let y = visible.maxY - size.height - 14.0
            return NSPoint(x: round(x), y: round(y))

        case .bottomCenter:
            let x = visible.midX - (size.width / 2.0)
            let y = visible.minY + 28.0
            return NSPoint(x: round(x), y: round(y))

        case .nearCursor:
            let rawX = mouseLocation.x + 16.0
            let rawY = mouseLocation.y - size.height - 16.0
            let clampedX = min(max(rawX, visible.minX + 8.0), visible.maxX - size.width - 8.0)
            let clampedY = min(max(rawY, visible.minY + 8.0), visible.maxY - size.height - 8.0)
            return NSPoint(x: round(clampedX), y: round(clampedY))
        }
    }

    /// Reads the screen-space bounding rectangle of the active text caret via Accessibility
    /// (`kAXSelectedTextRangeAttribute` + `kAXBoundsForRangeParameterizedAttribute`), converted to AppKit coordinates.
    private func queryFocusedTextCaretRect() -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.035)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedRef else {
            return nil
        }

        let element = focusedRef as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.035)
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeRef else {
            return nil
        }

        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeRef,
            &boundsRef
        ) == .success, let boundsRef else {
            return nil
        }

        let axValue = boundsRef as! AXValue
        var axRect = CGRect.zero
        guard AXValueGetType(axValue) == .cgRect, AXValueGetValue(axValue, .cgRect, &axRect) else {
            return nil
        }
        guard axRect.height > 0, axRect.origin.x.isFinite, axRect.origin.y.isFinite else {
            return nil
        }

        // Accessibility uses top-left origin relative to the primary display; AppKit uses bottom-left.
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        let appKitY = primaryHeight - axRect.origin.y - axRect.height
        return CGRect(x: axRect.origin.x, y: appKitY, width: max(2, axRect.width), height: axRect.height)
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
