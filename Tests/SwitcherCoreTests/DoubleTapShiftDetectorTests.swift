import Testing
@testable import SwitcherCore

@Suite("DoubleTapShiftDetector")
struct DoubleTapShiftDetectorTests {
    @Test("Quick double-tap triggers")
    func quickDoubleTapTriggers() {
        var detector = DoubleTapShiftDetector(maxIntervalSeconds: 0.35)

        let t1 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: false, timestamp: 1.00)
        let t2 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.05)
        let t3 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: false, timestamp: 1.15)
        let t4 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.25)

        #expect(!t1)
        #expect(!t2)
        #expect(!t3)
        #expect(t4)
    }

    @Test("Slow double-tap does not trigger")
    func slowDoubleTapDoesNotTrigger() {
        var detector = DoubleTapShiftDetector(maxIntervalSeconds: 0.35)

        let t1 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: false, timestamp: 1.00)
        let t2 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.05)
        let t3 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: false, timestamp: 1.60)
        let t4 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.65)

        #expect(!t1)
        #expect(!t2)
        #expect(!t3)
        #expect(!t4)
    }

    @Test("Typing a capital letter does not count as a Shift tap")
    func typingCapitalLetterDoesNotCountAsTap() {
        var detector = DoubleTapShiftDetector(maxIntervalSeconds: 0.35)

        // First Shift held while typing 'H'
        let t1 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: false, timestamp: 1.00)
        detector.handleNonModifierKeyDown()
        let t2 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.08)

        // Followed immediately by a solo Shift tap -> should NOT trigger
        let t3 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: false, timestamp: 1.15)
        let t4 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.20)

        #expect(!t1)
        #expect(!t2)
        #expect(!t3)
        #expect(!t4)
    }

    @Test("Intervening key between taps cancels double-tap")
    func interveningKeyBetweenTapsCancelsDoubleTap() {
        var detector = DoubleTapShiftDetector(maxIntervalSeconds: 0.35)

        let t1 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: false, timestamp: 1.00)
        let t2 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.05)

        detector.handleNonModifierKeyDown()

        let t3 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: false, timestamp: 1.15)
        let t4 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.20)

        #expect(!t1)
        #expect(!t2)
        #expect(!t3)
        #expect(!t4)
    }

    @Test("Other modifier held cancels double-tap")
    func otherModifierHeldCancelsDoubleTap() {
        var detector = DoubleTapShiftDetector(maxIntervalSeconds: 0.35)

        let t1 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: true, timestamp: 1.00)
        let t2 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.05)
        let t3 = detector.handleFlagsChanged(shiftPressed: true, otherModifiersPressed: false, timestamp: 1.15)
        let t4 = detector.handleFlagsChanged(shiftPressed: false, otherModifiersPressed: false, timestamp: 1.20)

        #expect(!t1)
        #expect(!t2)
        #expect(!t3)
        #expect(!t4)
    }
}
