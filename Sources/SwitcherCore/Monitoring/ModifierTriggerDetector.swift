import Foundation

/// Event emitted when a clean modifier-only key tap or chord completes without any intervening key press.
public enum ModifierTriggerEvent: Equatable, Sendable {
    /// A single left/right modifier key was tapped and released cleanly.
    case singleModifierTap(ModifierKeySide)
    /// A multi-modifier chord (e.g. `⌃ + ⇧` or `⌘ + ⇧`) was pressed and released cleanly.
    case modifierChord(KeyModifierFlags)
}

/// Side-specific macOS hardware modifier keycodes.
public enum ModifierKeySide: Equatable, Hashable, Sendable {
    case leftCommand   // kVK_Command (55)
    case rightCommand  // kVK_RightCommand (54)
    case leftOption    // kVK_Option (58)
    case rightOption   // kVK_RightOption (61)
    case leftShift     // kVK_Shift (56)
    case rightShift    // kVK_RightShift (60)
    case leftControl   // kVK_Control (59)
    case rightControl  // kVK_RightControl (62)

    public init?(keyCode: UInt16) {
        switch keyCode {
        case 55: self = .leftCommand
        case 54: self = .rightCommand
        case 58: self = .leftOption
        case 61: self = .rightOption
        case 56: self = .leftShift
        case 60: self = .rightShift
        case 59: self = .leftControl
        case 62: self = .rightControl
        default: return nil
        }
    }

    public var modifierFlag: KeyModifierFlags {
        switch self {
        case .leftCommand, .rightCommand: return .command
        case .leftOption, .rightOption: return .option
        case .leftShift, .rightShift: return .shift
        case .leftControl, .rightControl: return .control
        }
    }
}

/// Deterministic state machine for clean modifier-only gestures:
/// - Single-tap Left/Right `⌘`, `⌥`, `⇧`, `⌃` (e.g., Right `⌥` to convert last word, Left `⌘` = EN / Right `⌘` = RU)
/// - Modifier-only chords (`⌃ + ⇧`, `⌘ + ⇧`, `⌥ + ⇧`)
/// Guarantees zero misfires when modifiers are held for normal shortcuts (`⌘C`, `⇧A`, `⌥←`) or held too long.
public struct ModifierTriggerDetector: Sendable {
    /// Maximum hold duration for a clean solo tap/chord (prevents accidental fires if user hesitates).
    public var maxHoldSeconds: TimeInterval

    private var activeSides: Set<ModifierKeySide> = []
    private var peakModifiers: KeyModifierFlags = []
    private var peakSides: Set<ModifierKeySide> = []
    private var pressStartTime: TimeInterval?
    private var dirtiedByNonModifierKey = false

    public init(maxHoldSeconds: TimeInterval = 0.45) {
        self.maxHoldSeconds = maxHoldSeconds
    }

    /// Processes a `flagsChanged` event with exact hardware `keyCode` and active `modifiers`.
    /// Emits a `ModifierTriggerEvent` only when **all** modifiers return to empty cleanly.
    public mutating func handleFlagsChanged(
        keyCode: UInt16,
        modifiers: KeyModifierFlags,
        timestamp: TimeInterval
    ) -> ModifierTriggerEvent? {
        let relevant = modifiers.intersection([.shift, .control, .option, .command])

        if let side = ModifierKeySide(keyCode: keyCode) {
            let isDown = relevant.contains(side.modifierFlag)
            if isDown {
                if activeSides.isEmpty {
                    pressStartTime = timestamp
                    dirtiedByNonModifierKey = false
                    peakModifiers = []
                    peakSides = []
                }
                activeSides.insert(side)
                peakSides.insert(side)
                peakModifiers.formUnion(relevant)
            } else {
                activeSides.remove(side)
            }
        } else if !relevant.isEmpty {
            peakModifiers.formUnion(relevant)
        }

        // Only evaluate when all modifiers have been released.
        guard relevant.isEmpty else {
            return nil
        }

        defer {
            activeSides.removeAll()
            peakModifiers = []
            peakSides.removeAll()
            pressStartTime = nil
            dirtiedByNonModifierKey = false
        }

        guard !dirtiedByNonModifierKey,
              let start = pressStartTime,
              (timestamp - start) <= maxHoldSeconds else {
            return nil
        }

        // Single side-specific modifier tap (e.g., Right Option alone or Left Command alone).
        if peakSides.count == 1, let onlySide = peakSides.first {
            return .singleModifierTap(onlySide)
        }

        // Multi-modifier chord (e.g., Control + Shift or Command + Shift).
        if peakModifiers.rawValue.nonzeroBitCount >= 2 {
            return .modifierChord(peakModifiers)
        }

        return nil
    }

    /// Must be called on any non-modifier `keyDown` or mouse click to invalidate the active gesture.
    public mutating func handleOtherInput() {
        dirtiedByNonModifierKey = true
    }

    public mutating func reset() {
        activeSides.removeAll()
        peakModifiers = []
        peakSides.removeAll()
        pressStartTime = nil
        dirtiedByNonModifierKey = false
    }
}
