import Testing
import TuneEngine
import TuneProtocol

/// The app's demo mode feeds these bytes through the same decoder as a real
/// unit, so they have to decode into plausible readings.
struct SimulatedIgnitionTests {
    @Test func driveCycleDecodes() {
        var ignition = SimulatedIgnition(profile: .drive)
        var decoder = TuneStreamDecoder()
        var live = LiveData()
        var peak = 0.0
        var frames = 0
        // Two minutes at 10 Hz covers more than one drive cycle.
        for _ in 0..<1200 {
            ignition.engine.step(0.1)
            for message in decoder.feed(ignition.liveFrames().flatMap(\.bytes)) {
                guard case .live(let frame) = message else { continue }
                live.apply(frame)
                frames += 1
            }
            peak = max(peak, live.rpm ?? 0)
            #expect((0...ignition.map.rpmLimit + 50).contains(live.rpm ?? -1))
        }
        #expect(decoder.skippedBytes == 0)
        #expect(frames == 1200 * 8)
        // Through the gears and into the limiter.
        #expect(peak > 4000)
        #expect((0...45).contains(live.advance ?? -1))
        #expect((12...15).contains(live.voltage ?? 0))
        #expect((18...70).contains(live.temperature ?? 0))
    }

    @Test func answersWakeAndVersion() {
        var ignition = SimulatedIgnition(profile: .idle)
        guard case .respond(let echo, _) = ignition.handle(TuneCommand.wake) else {
            Issue.record("no reply to wake")
            return
        }
        #expect(echo == TuneCommand.wake)
        guard case .respond(let report, _) = ignition.handle(TuneCommand.versionRequest) else {
            Issue.record("no reply to the version request")
            return
        }
        var decoder = TuneStreamDecoder()
        guard case .version(let version) = decoder.feed(report).first else {
            Issue.record("version report doesn't decode")
            return
        }
        #expect(version.firmware == SimulatedIgnition.firmware)
    }
}
