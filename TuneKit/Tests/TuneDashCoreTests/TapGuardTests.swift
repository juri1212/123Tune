import Foundation
import Testing
import TuneDashCore

@Suite struct TapGuardTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Which of the taps, given as seconds after `start`, the guard lets through.
    private func accepted(_ taps: [TimeInterval], interval: TimeInterval = 0.7) -> [Bool] {
        var tapGuard = TapGuard(interval: interval)
        return taps.map { tapGuard.accept(at: start + $0) }
    }

    @Test func acceptsTheFirstTap() {
        #expect(accepted([0]) == [true])
    }

    @Test func swallowsTheSecondTapOfADoubleTap() {
        // A swallowed tap doesn't extend the lock.
        #expect(accepted([0, 0.25, 0.75]) == [true, false, true])
    }

    @Test func tripleTapStartsButDoesNotStop() {
        // Record, then two quick taps that would open the Stop confirmation and hit Stop.
        #expect(accepted([0, 0.2, 0.4]) == [true, false, false])
    }

    @Test func defaultSwallowsAnUnsureSecondTap() {
        // The usability tester tapped Record again about a second later.
        var tapGuard = TapGuard()
        let first = tapGuard.accept(at: start)
        let second = tapGuard.accept(at: start + 1.0)
        let third = tapGuard.accept(at: start + 2.0)
        #expect(first && !second && third)
    }

    @Test func acceptsADeliberateNextTap() {
        #expect(accepted([0, 1.5]) == [true, true])
    }

    @Test func armLocksWithoutATap() {
        var tapGuard = TapGuard(interval: 0.7)
        tapGuard.arm(at: start)
        #expect(tapGuard.isLocked(at: start + 0.5))
        let early = tapGuard.accept(at: start + 0.5)
        #expect(!early)
        #expect(!tapGuard.isLocked(at: start + 0.8))
        let later = tapGuard.accept(at: start + 0.8)
        #expect(later)
    }
}
