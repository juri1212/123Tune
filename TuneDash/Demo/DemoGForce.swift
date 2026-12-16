import Foundation
import TuneDashCore

/// G-forces for the demo's G-force gauge, since the iPhone isn't in a car then: along the
/// car from the simulated car's speed changes, sideways from that speed on a made-up
/// winding road, whose bends tighten and open with the distance driven.
struct DemoGForce {
    private var last: (time: TimeInterval, speed: Double)?
    private var distance = 0.0
    private var longitudinal = 0.0

    /// Bends of about 150 m radius at their tightest, every few hundred metres.
    private static func curvature(at distance: Double) -> Double {
        sin(2 * .pi * distance / 420) / 220 + sin(2 * .pi * distance / 170 + 1) / 520
    }

    /// The car's g-forces at `speed` (m/s), with `time` in seconds on any steady clock.
    mutating func update(speed: Double, at time: TimeInterval) -> GReading {
        defer { last = (time, speed) }
        guard let last, time > last.time else { return GReading(lateral: 0, longitudinal: longitudinal) }
        let dt = min(time - last.time, 0.5)
        distance += (speed + last.speed) / 2 * dt
        // The engine's speed comes in small steps; smooth them as the meter's filter would.
        let raw = (speed - last.speed) / dt / GForceMeter.standardGravity
        longitudinal += (raw - longitudinal) * min(1, dt * 4)
        let lateral = speed * speed * Self.curvature(at: distance) / GForceMeter.standardGravity
        return GReading(lateral: lateral, longitudinal: longitudinal)
    }
}
