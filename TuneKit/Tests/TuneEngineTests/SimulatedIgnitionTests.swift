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

    /// The demo's speed readout: pulls away, tops out around 90 km/h, stops again.
    @Test func driveCycleHasRoadSpeed() {
        var engine = EngineModel(profile: .drive, rpmLimit: 4650)
        var speeds: [Double] = []
        for _ in 0..<1200 {
            engine.step(0.1)
            speeds.append(engine.speed)
        }
        #expect(speeds.allSatisfy { (0...26).contains($0) })
        #expect(speeds.max()! > 24)
        // No jumps at the shifts: at most a hard pull's worth in 0.1 s.
        for (previous, speed) in zip(speeds, speeds.dropFirst()) {
            #expect(abs(speed - previous) < 1)
        }
        // Stands for the blips at the end of each cycle, and at the start.
        #expect(speeds.filter { $0 == 0 }.count > 100)

        var idle = EngineModel(profile: .idle, rpmLimit: 4650)
        idle.step(0.1)
        #expect(idle.speed == 0)
    }

    /// The demo replays recorded readings through these frames.
    @Test func encodesGivenReadings() {
        var live = LiveData()
        live.rpm = 3150
        live.advance = 28.5
        live.manifoldPressure = 64
        live.temperature = 54
        live.voltage = 13.8
        live.coilCurrent = 2.9
        live.tuningMode = false
        var decoder = TuneStreamDecoder()
        var decoded = LiveData()
        for message in decoder.feed(SimulatedIgnition.liveFrames(live).flatMap(\.bytes)) {
            guard case .live(let frame) = message else { continue }
            decoded.apply(frame)
        }
        #expect(abs((decoded.rpm ?? 0) - 3150) < 30)
        #expect(abs((decoded.advance ?? 0) - 28.5) <= 0.5)
        #expect(decoded.manifoldPressure == 64)
        #expect(decoded.temperature == 54)
        #expect(abs((decoded.voltage ?? 0) - 13.8) < 0.1)
        #expect(abs((decoded.coilCurrent ?? 0) - 2.9) < 0.1)
        #expect(decoded.tuningMode == false)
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

    /// tune-sim's ignition switch: off stops the engine and lets it cool, on
    /// starts it again from a standstill.
    @Test func ignitionOffAndOn() {
        var ignition = SimulatedIgnition(profile: .drive)
        _ = ignition.handle([TuneCommand.tuningToggle])
        for _ in 0..<1200 { ignition.step(0.1) }
        let warm = ignition.engine.temperature
        #expect(ignition.engine.rpm > 0)

        ignition.powerOff()
        #expect(!ignition.isPoweredOn)
        #expect(!ignition.map.tuningMode)
        for _ in 0..<600 { ignition.step(0.1) }
        #expect(ignition.engine.rpm == 0)
        #expect(ignition.engine.speed == 0)
        #expect(ignition.engine.coilCurrent == 0)
        #expect(ignition.engine.temperature < warm)
        let cooled = ignition.engine.temperature

        ignition.powerOn()
        #expect(ignition.engine.rpm == 0)
        #expect(ignition.engine.temperature == cooled)
        // Idles within a couple of seconds, at the start of the drive cycle.
        for _ in 0..<20 { ignition.step(0.1) }
        #expect((700...1000).contains(ignition.engine.rpm))
    }
}
