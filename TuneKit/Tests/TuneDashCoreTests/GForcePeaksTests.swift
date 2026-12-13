import Testing
import TuneDashCore

@Suite struct GForcePeaksTests {
    @Test func keepsTheStrongestEachWay() {
        var peaks = GForcePeaks()
        #expect(peaks.isEmpty)
        peaks.record(GReading(lateral: 0.42, longitudinal: 0.1))
        peaks.record(GReading(lateral: -0.61, longitudinal: -0.8))
        peaks.record(GReading(lateral: 0.3, longitudinal: 0.25))
        peaks.record(GReading(lateral: -0.2, longitudinal: -0.5))
        #expect(peaks.right == 0.42)
        #expect(peaks.left == 0.61)
        #expect(peaks.accelerating == 0.25)
        #expect(peaks.braking == 0.8)
        #expect(!peaks.isEmpty)
    }

    @Test func oneWayLeavesTheOtherAtZero() {
        var peaks = GForcePeaks()
        peaks.record(GReading(lateral: 0.5, longitudinal: 0.2))
        #expect(peaks.left == 0)
        #expect(peaks.braking == 0)
    }

    @Test func resetClearsAll() {
        var peaks = GForcePeaks()
        peaks.record(GReading(lateral: -0.5, longitudinal: -0.7))
        peaks.reset()
        #expect(peaks.isEmpty)
    }

    @Test func magnitudeCombinesBoth() {
        #expect(abs(GReading(lateral: 0.3, longitudinal: -0.4).magnitude - 0.5) < 1e-12)
    }
}
