import Foundation

/// Deterministic state machine that detects a clean double-tap of the Shift key
/// without triggering when Shift is used normally to capitalize letters or invoke shortcuts.
public struct DoubleTapShiftDetector: Sendable {
    /// Maximum allowed duration between the first Shift release and the second Shift release.
    public var maxIntervalSeconds: TimeInterval

    /// Minimum interval to filter electrical/hardware key bounce.
    public var minIntervalSeconds: TimeInterval

    private var isShiftDown = false
    private var shiftDirtiedByOtherInput = false
    private var lastCleanTapReleaseTime: TimeInterval?

    public init(
        maxIntervalSeconds: TimeInterval = 0.35,
        minIntervalSeconds: TimeInterval = 0.02
    ) {
        self.maxIntervalSeconds = maxIntervalSeconds
        self.minIntervalSeconds = minIntervalSeconds
    }

    /// Processes a `flagsChanged` event.
    /// - Returns: `true` if the second clean Shift tap just completed within `maxIntervalSeconds`.
    public mutating func handleFlagsChanged(
        shiftPressed: Bool,
        otherModifiersPressed: Bool,
        timestamp: TimeInterval
    ) -> Bool {
        if otherModifiersPressed {
            shiftDirtiedByOtherInput = true
            lastCleanTapReleaseTime = nil
        }

        if shiftPressed && !isShiftDown {
            // Shift key pressed down.
            isShiftDown = true
            shiftDirtiedByOtherInput = otherModifiersPressed
            return false
        }

        if !shiftPressed && isShiftDown {
            // Shift key released.
            isShiftDown = false

            guard !shiftDirtiedByOtherInput && !otherModifiersPressed else {
                shiftDirtiedByOtherInput = false
                lastCleanTapReleaseTime = nil
                return false
            }

            if let previous = lastCleanTapReleaseTime {
                let delta = timestamp - previous
                if delta >= minIntervalSeconds && delta <= maxIntervalSeconds {
                    lastCleanTapReleaseTime = nil
                    return true
                }
            }

            lastCleanTapReleaseTime = timestamp
            return false
        }

        return false
    }

    /// Must be called on any non-modifier `keyDown` event so typing capital letters
    /// or keys between two Shift taps cancels double-tap detection.
    public mutating func handleNonModifierKeyDown() {
        if isShiftDown {
            shiftDirtiedByOtherInput = true
        }
        lastCleanTapReleaseTime = nil
    }

    /// Resets all internal state (e.g., on focus change, mouse click, or secure input).
    public mutating func reset() {
        isShiftDown = false
        shiftDirtiedByOtherInput = false
        lastCleanTapReleaseTime = nil
    }
}
