import Foundation
import TuneEngine
import TuneProtocol
import TuneTrack

/// A simulated 123\TUNE+ inside the app, so TuneDash can be tried without a car,
/// by new users and by App Review. It runs the Mac simulator's drive cycle and
/// sends the same bytes as a real unit, so the decoder, the gauges and the
/// recordings work as they do with the car.
///
/// It doesn't answer commands, so no firmware version shows in demo mode.
/// In place of GPS it reports the simulated car's road speed.
///
/// While a demo recording runs, it plays the sample drive instead (see
/// `play`), so the gauges show what the saved file will hold.
final class DemoLink: TuneLink {
    /// Live-data bursts per second, as tune-sim sends by default.
    static let rate = 10.0

    var onEvent: ((LinkEvent) -> Void)?
    /// Road speed in m/s, with every burst.
    var onSpeed: ((Double) -> Void)?

    /// Seconds of the sample drive played so far, nil when not playing.
    private(set) var played: TimeInterval?

    private var ignition = SimulatedIgnition(profile: .drive)
    private var engine: Task<Void, Never>?
    private var drive: TrackTimeline?
    /// What went out last, for easing between the drive cycle and the sample drive.
    private var shown = LiveData()
    private var shownSpeed = 0.0

    func open() {
        guard engine == nil else { return }
        DebugLog.log(.link, "Demo engine starting")
        engine = Task { [weak self] in
            // A moment of "Connecting…", as with a real unit.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.onEvent?(.connected("demo engine"))
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1 / Self.rate))
                let now = clock.now
                // After a pause in the background, carry on where it left off.
                let dt = min((now - last) / .seconds(1), 0.5)
                last = now
                guard !Task.isCancelled, let self else { return }
                step(dt)
            }
        }
    }

    /// Plays the sample drive from its start, in place of the drive cycle.
    func play(_ drive: TrackTimeline) {
        DebugLog.log(.link, "Demo playing the sample drive")
        self.drive = drive
        played = 0
    }

    /// Back to the drive cycle, from where the sample drive left the needles.
    /// Returns the seconds that were played.
    @discardableResult
    func stopPlaying() -> TimeInterval? {
        guard let played else { return nil }
        DebugLog.log(.link, "Demo stopped the sample drive after \(Int(played)) s")
        ignition.engine.profile = .drive
        ignition.engine.carryOn(from: shown, speed: shownSpeed)
        drive = nil
        self.played = nil
        return played
    }

    func send(_ bytes: [UInt8]) {}

    func close() {
        engine?.cancel()
        engine = nil
    }

    private func step(_ dt: Double) {
        if let drive, let played {
            let elapsed = played + dt
            self.played = elapsed
            if elapsed <= drive.duration {
                let sample = drive.sample(atElapsed: elapsed)
                ease(to: sample.ignition ?? shown, speed: sample.speed ?? 0, dt: dt)
                send(SimulatedIgnition.liveFrames(shown), speed: shownSpeed)
                return
            }
            // Past the end the car stands parked, engine idling.
            if ignition.engine.profile != .idle {
                ignition.engine.profile = .idle
                ignition.engine.carryOn(from: shown, speed: 0)
            }
        }
        ignition.engine.step(dt)
        let frames = ignition.liveFrames()
        shown = Self.decode(frames)
        shownSpeed = ignition.engine.speed
        send(frames, speed: shownSpeed)
    }

    private func send(_ frames: [LiveFrame], speed: Double) {
        onEvent?(.bytes(frames.flatMap(\.bytes)))
        onSpeed?(speed)
    }

    /// Follows the sample drive with the drive cycle's lag, so the needles
    /// swing over when it starts rather than jump.
    private func ease(to target: LiveData, speed: Double, dt: Double) {
        let f = min(1, dt * 9)
        func mix(_ a: Double?, _ b: Double?) -> Double? {
            guard let b else { return a }
            guard let a else { return b }
            return a + (b - a) * f
        }
        shown.rpm = mix(shown.rpm, target.rpm)
        shown.advance = mix(shown.advance, target.advance)
        shown.manifoldPressure = mix(shown.manifoldPressure, target.manifoldPressure)
        shown.temperature = mix(shown.temperature, target.temperature)
        shown.voltage = mix(shown.voltage, target.voltage)
        shown.coilCurrent = mix(shown.coilCurrent, target.coilCurrent)
        shown.tuningMode = target.tuningMode ?? shown.tuningMode
        shownSpeed += (speed - shownSpeed) * f
    }

    private static func decode(_ frames: [LiveFrame]) -> LiveData {
        var live = LiveData()
        for frame in frames { live.apply(frame) }
        return live
    }
}
