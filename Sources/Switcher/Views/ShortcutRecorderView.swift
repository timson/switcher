import SwiftUI
import AppKit
import SwitcherCore

/// Identifies which global hotkey slot is currently capturing a custom shortcut.
enum ShortcutRecorderSlot: Hashable {
    case cycleLayout
    case convertLastWord
    case undoAutoSwitch
}

/// Captures an arbitrary key combination inside the Preferences window via a local `NSEvent` monitor.
@MainActor
final class ShortcutRecorderController: ObservableObject {
    @Published private(set) var activeSlot: ShortcutRecorderSlot?
    @Published private(set) var validationHint: String?

    /// Notifies `AppController` when recording starts/stops so global hotkeys pause while recording.
    var onRecordingStateChanged: ((Bool) -> Void)?

    nonisolated(unsafe) private var eventMonitor: Any?

    deinit {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }

    func startRecording(
        slot: ShortcutRecorderSlot,
        onCaptured: @escaping @MainActor (CustomShortcut) -> Void
    ) {
        stopRecording()
        activeSlot = slot
        validationHint = "Press shortcut (Esc to cancel)..."
        onRecordingStateChanged?(true)

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let keyCode = event.keyCode

            // Escape cancels recording without changing the current shortcut.
            if keyCode == 53 {
                self.stopRecording()
                return nil
            }

            let modifiers = Self.extractModifiers(event.modifierFlags)
            let candidate = CustomShortcut(keyCode: keyCode, modifiers: modifiers)

            guard candidate.isValidGlobalHotkey else {
                self.validationHint = "Include ⌘, ⌥, or ⌃ (or press F1–F20)"
                return nil
            }

            onCaptured(candidate)
            self.stopRecording()
            return nil
        }
    }

    func stopRecording() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        activeSlot = nil
        validationHint = nil
        onRecordingStateChanged?(false)
    }

    private static func extractModifiers(_ flags: NSEvent.ModifierFlags) -> KeyModifierFlags {
        var result: KeyModifierFlags = []
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.command) { result.insert(.command) }
        return result
    }
}

/// Reusable inline SwiftUI row for recording or clearing a custom shortcut override.
struct ShortcutRecorderRow: View {
    let label: String
    let slot: ShortcutRecorderSlot
    let currentCustom: CustomShortcut?
    @ObservedObject var recorder: ShortcutRecorderController
    let onRecord: @MainActor (CustomShortcut) -> Void
    let onClear: @MainActor () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            if recorder.activeSlot == slot {
                Text(recorder.validationHint ?? "Press shortcut...")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color.accentColor.opacity(0.14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(Color.accentColor, lineWidth: 1)
                            )
                    )

                Button("Cancel") {
                    recorder.stopRecording()
                }
                .controlSize(.small)
            } else {
                if let custom = currentCustom {
                    Text(custom.displayLabel)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.14)))
                        .foregroundStyle(Color.accentColor)
                }

                Button(currentCustom == nil ? "Record Custom…" : "Re-record") {
                    recorder.startRecording(slot: slot, onCaptured: onRecord)
                }
                .controlSize(.small)

                if currentCustom != nil {
                    Button {
                        onClear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear custom shortcut and use preset")
                }
            }
        }
    }
}
