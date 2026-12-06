import Foundation
import Testing
import TuneDashCore

@Suite struct PeakHoldTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func keepsTheHighestReading() {
        var peak = PeakHold()
        peak.record(2_000, at: start)
        peak.record(4_400, at: start + 1)
        peak.record(3_100, at: start + 2)
        #expect(peak.rpm == 4_400)
        #expect(peak.hasPeak)
    }

    @Test func survivesAShortQuietSpell() {
        // A stall at a junction or a brief Bluetooth drop: the drive goes on.
        var peak = PeakHold(expiry: 60)
        peak.record(4_400, at: start)
        let r1 = peak.expire(at: start + 30)
        #expect(!r1)
        #expect(peak.rpm == 4_400)
        peak.record(1_000, at: start + 45)
        let r2 = peak.expire(at: start + 100)
        #expect(!r2)
        #expect(peak.rpm == 4_400)
    }

    @Test func clearsAfterTheIgnitionHasBeenOffForLong() {
        var peak = PeakHold(expiry: 60)
        peak.record(5_200, at: start)
        let r3 = peak.expire(at: start + 61)
        #expect(r3)
        #expect(peak.rpm == 0)
        #expect(!peak.hasPeak)
        #expect(peak.lastLiveAt == nil)
    }

    @Test func clearsWhenTheAppComesBackTheNextDay() {
        var peak = PeakHold()
        peak.record(5_200, at: start)
        let r4 = peak.expire(at: start + 14 * 3_600)
        #expect(r4)
        #expect(peak.rpm == 0)
    }

    @Test func nextDriveStartsFromZero() {
        var peak = PeakHold(expiry: 60)
        peak.record(5_200, at: start)
        peak.expire(at: start + 120)
        peak.record(2_500, at: start + 130)
        #expect(peak.rpm == 2_500)
    }

    @Test func resetClearsAtOnce() {
        var peak = PeakHold()
        peak.record(5_200, at: start)
        peak.reset()
        #expect(peak.rpm == 0)
        let r5 = peak.expire(at: start + 3_600)
        #expect(!r5)
    }

    @Test func resetToLiveStartsFromTheCurrentRPM() {
        var peak = PeakHold()
        peak.record(5_200, at: start)
        peak.reset(toLive: 1_800, at: start + 1)
        #expect(peak.rpm == 1_800)
        peak.reset(toLive: nil, at: start + 2)
        #expect(peak.rpm == 0)
    }
}
