import Testing
@testable import SwitcherCore

@Suite("HotkeyConfiguration")
struct HotkeyConfigurationTests {
    @Test("Option+Space matches only exact Option+Space")
    func optionSpaceMatchesOnlyExactOptionSpace() {
        #expect(CycleHotkeyPreset.optionSpace.matchesKeyDown(keyCode: 49, modifiers: [.option]))
        #expect(CycleHotkeyPreset.optionSpace.matchesKeyDown(keyCode: 49, modifiers: [.option, .capsLock]))
        #expect(!CycleHotkeyPreset.optionSpace.matchesKeyDown(keyCode: 49, modifiers: [.option, .command]))
        #expect(!CycleHotkeyPreset.optionSpace.matchesKeyDown(keyCode: 49, modifiers: []))
        #expect(!CycleHotkeyPreset.optionSpace.matchesKeyDown(keyCode: 36, modifiers: [.option]))
    }

    @Test("Control+Space and Command+Shift+Space matching")
    func controlSpaceAndCommandShiftSpace() {
        #expect(CycleHotkeyPreset.controlSpace.matchesKeyDown(keyCode: 49, modifiers: [.control]))
        #expect(!CycleHotkeyPreset.controlSpace.matchesKeyDown(keyCode: 49, modifiers: [.control, .shift]))

        #expect(CycleHotkeyPreset.commandShiftSpace.matchesKeyDown(keyCode: 49, modifiers: [.command, .shift]))
        #expect(!CycleHotkeyPreset.commandShiftSpace.matchesKeyDown(keyCode: 49, modifiers: [.command]))
    }

    @Test("Double-Tap Shift and Disabled never match keyDown")
    func doubleTapShiftAndDisabledNeverMatchKeyDown() {
        #expect(!CycleHotkeyPreset.doubleTapShift.matchesKeyDown(keyCode: 49, modifiers: [.shift]))
        #expect(!CycleHotkeyPreset.disabled.matchesKeyDown(keyCode: 49, modifiers: [.option]))
    }
}
