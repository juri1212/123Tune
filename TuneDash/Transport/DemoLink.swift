import Foundation
import TuneEngine
import TuneProtocol

/// A simulated 123\TUNE+ inside the app, so TuneDash can be tried without a car,
/// by new users and by App Review. It runs the Mac simulator's drive cycle and
/// sends the same bytes as a real unit, so the decoder, the gauges and the
/// recordings work as they do with the car.
///
/// It doesn't answer commands, so no firmware version shows in demo mode.
/// In place of GPS it reports the simulated car's road speed.
final class DemoLink: TuneLink {
    /// Live-data bursts per second, as tune-sim sends by default.
    static let rate = 10.0

    var onEvent: ((LinkEvent) -> Void)?
    /// Road speed in m/s, with every burst.
    var onSpeed: ((Double) -> Void)?

    private var ignition = SimulatedIgnition(profile: .drive)
    private var engine: Task<Void, Never>?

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
                ignition.engine.step(dt)
                onEvent?(.bytes(ignition.liveFrames().flatMap(\.bytes)))
                onSpeed?(ignition.engine.speed)
            }
        }
    }

    func send(_ bytes: [UInt8]) {}

    func close() {
        engine?.cancel()
        engine = nil
    }
}
