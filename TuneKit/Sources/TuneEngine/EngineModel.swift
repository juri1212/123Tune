import Foundation
import TuneProtocol

/// A fake engine that gives the dashboard something worth looking at.
///
/// The upstream simulator holds a fixed 1500 rpm. This model drives through
/// the gears, idles, blips the throttle and hits the 4650 rpm rev limiter that
/// is the simulator's default RPM limit. The drive profile also has a road
/// speed, for the app's demo mode.
public struct EngineModel: Sendable {
    public enum Profile: Equatable, Sendable {
        /// Pull away, shift through four gears, cruise, coast, idle, blip to the limiter.
        case drive
        /// Smooth sweep idle → limiter → idle.
        case sweep
        case idle
        /// Hold a fixed rpm.
        case hold(Double)

        public init?(argument: String) {
            switch argument.lowercased() {
            case "drive": self = .drive
            case "sweep": self = .sweep
            case "idle": self = .idle
            default:
                guard let rpm = Double(argument), rpm >= 0 else { return nil }
                self = .hold(rpm)
            }
        }

        public var label: String {
            switch self {
            case .drive: "drive"
            case .sweep: "sweep"
            case .idle: "idle"
            case .hold(let rpm): "hold \(Int(rpm))"
            }
        }
    }

    /// What the drivetrain does during a segment, for the road speed.
    private enum Drive {
        /// In gear: road speed follows rpm.
        case gear(Int)
        /// Clutch in for a shift: the car rolls on.
        case clutch
        /// Neutral and on the brakes, until the car stands.
        case neutral
    }

    /// One piece of the drive cycle: ramp rpm from → to while holding a manifold pressure.
    private struct Segment {
        var duration: Double
        var from: Double
        var to: Double
        var kPa: Double
        var easeOut = false
        var drive = Drive.neutral
    }

    private static let idleRPM = 850.0

    /// Engine rpm per m/s of road speed in each gear, like a 1960s saloon with
    /// a four-speed box: 4th gives 90 km/h at 3400 rpm. The shift points of the
    /// drive cycle land each gear at the speed the last one left off.
    private static let rpmPerSpeed = [0, 464, 277, 187, 136.0]
    /// The most a classic car pulls, m/s². Also slips the clutch when pulling away.
    private static let maxAcceleration = 5.0
    /// Rolling with the clutch in, m/s².
    private static let rollingDeceleration = 0.3
    /// Braking to a stop in neutral, m/s².
    private static let brakingDeceleration = 4.0

    private static let driveCycle: [Segment] = [
        .init(duration: 4, from: 850, to: 850, kPa: 35),
        // 1st
        .init(duration: 1.6, from: 850, to: 4200, kPa: 92, drive: .gear(1)),
        .init(duration: 0.4, from: 4200, to: 2500, kPa: 28, drive: .clutch),
        // 2nd
        .init(duration: 2.4, from: 2500, to: 4300, kPa: 88, drive: .gear(2)),
        .init(duration: 0.4, from: 4300, to: 2900, kPa: 28, drive: .clutch),
        // 3rd
        .init(duration: 3.5, from: 2900, to: 4400, kPa: 80, drive: .gear(3)),
        .init(duration: 0.4, from: 4400, to: 3200, kPa: 28, drive: .clutch),
        // 4th, then cruise
        .init(duration: 4, from: 3200, to: 3400, kPa: 70, easeOut: true, drive: .gear(4)),
        .init(duration: 6, from: 3400, to: 3300, kPa: 55, drive: .gear(4)),
        // Coast down in 4th, brake to a stop in neutral and idle
        .init(duration: 6, from: 3300, to: 1300, kPa: 22, easeOut: true, drive: .gear(4)),
        .init(duration: 0.8, from: 1300, to: 900, kPa: 30, easeOut: true),
        .init(duration: 3, from: 900, to: 850, kPa: 35),
        // Blips in neutral; the last one runs into the limiter
        .init(duration: 0.5, from: 850, to: 3000, kPa: 75),
        .init(duration: 0.9, from: 3000, to: 900, kPa: 24, easeOut: true),
        .init(duration: 1.5, from: 900, to: 850, kPa: 35),
        .init(duration: 0.6, from: 850, to: 4900, kPa: 92),
        .init(duration: 1.5, from: 4900, to: 4900, kPa: 92),
        .init(duration: 1.2, from: 4900, to: 900, kPa: 22, easeOut: true),
    ]
    private static let driveCycleLength = driveCycle.reduce(0) { $0 + $1.duration }

    public var profile: Profile {
        didSet { time = 0 }
    }
    public var rpmLimit: Double

    public private(set) var rpm = 0.0
    public private(set) var manifoldPressure = 100.0
    public private(set) var temperature = 18.0
    public private(set) var voltage = 12.4
    public private(set) var coilCurrent = 0.0
    public private(set) var limiterActive = false
    /// Road speed in m/s. Only the drive profile moves; the others stand.
    public private(set) var speed = 0.0

    private var time = 0.0
    private var uptime = 0.0
    private var generator = SystemRandomNumberGenerator()

    public init(profile: Profile, rpmLimit: Double) {
        self.profile = profile
        self.rpmLimit = rpmLimit
    }

    public mutating func step(_ dt: Double) {
        time += dt
        uptime += dt

        var (targetRPM, targetKPa, drive) = target(at: time)

        // From the noise-free rpm, so the speed doesn't flicker with the needle.
        switch drive {
        case .gear(let gear):
            let change = (targetRPM / Self.rpmPerSpeed[gear] - speed) * min(1, dt * 9)
            speed += min(change, Self.maxAcceleration * dt)
        case .clutch:
            speed = max(0, speed - Self.rollingDeceleration * dt)
        case .neutral:
            speed = max(0, speed - Self.brakingDeceleration * dt)
        }

        if targetRPM > 0 {
            targetRPM += noise(targetRPM < 1000 ? 18 : 30)
        }

        // Lag so the needle doesn't jump between segments.
        rpm += (targetRPM - rpm) * min(1, dt * 9)
        manifoldPressure += (targetKPa - manifoldPressure) * min(1, dt * 6)

        // Rev limiter: the ignition cuts sparks, rpm bounces just under the limit.
        limiterActive = rpm >= rpmLimit
        if limiterActive {
            rpm = rpmLimit - Double.random(in: 0...120, using: &generator)
        }
        rpm = max(0, rpm)

        // Warm up from ambient to ~65 °C in a few minutes.
        temperature += (65 - temperature) * min(1, dt / 150)

        let charging = rpm > 1100
        let targetVoltage = rpm < 100 ? 12.4 : (charging ? 14.2 : 13.5)
        voltage += (targetVoltage - voltage) * min(1, dt * 2) + noise(0.02)

        // Dwell gets shorter as rpm rises, so average coil current drops a bit.
        coilCurrent = rpm < 100 ? 0 : max(0, 3.1 - rpm / 8000 * 0.7 + noise(0.05))
    }

    /// The ignition is switched off: the engine stands and cools down towards
    /// ambient over a quarter of an hour or so.
    public mutating func park(_ dt: Double) {
        rpm = 0
        speed = 0
        manifoldPressure = 100
        coilCurrent = 0
        limiterActive = false
        voltage = 12.4
        temperature += (18 - temperature) * min(1, dt / 600)
    }

    /// The ignition is switched on again: the profile starts over from a
    /// standstill, at whatever temperature the engine has cooled to.
    public mutating func restart() {
        time = 0
        rpm = 0
        speed = 0
    }

    /// Starts the profile over from the given state, so the needles move on
    /// from where something else left them rather than jump.
    public mutating func carryOn(from live: LiveData, speed: Double) {
        time = 0
        rpm = live.rpm ?? rpm
        manifoldPressure = live.manifoldPressure ?? manifoldPressure
        temperature = live.temperature ?? temperature
        voltage = live.voltage ?? voltage
        self.speed = speed
    }

    private func target(at t: Double) -> (rpm: Double, kPa: Double, drive: Drive) {
        switch profile {
        case .idle:
            return (Self.idleRPM, 35, .neutral)
        case .hold(let value):
            return (value, value < 1000 ? 35 : 60, .neutral)
        case .sweep:
            let phase = 0.5 - 0.5 * cos(2 * .pi * t / 10)
            let rpm = Self.idleRPM + (rpmLimit + 150 - Self.idleRPM) * phase
            return (rpm, 30 + 60 * phase, .neutral)
        case .drive:
            var local = t.truncatingRemainder(dividingBy: Self.driveCycleLength)
            for segment in Self.driveCycle {
                if local <= segment.duration {
                    var f = local / segment.duration
                    if segment.easeOut { f = 1 - (1 - f) * (1 - f) }
                    return (segment.from + (segment.to - segment.from) * f, segment.kPa, segment.drive)
                }
                local -= segment.duration
            }
            return (Self.idleRPM, 35, .neutral)
        }
    }

    private mutating func noise(_ amplitude: Double) -> Double {
        Double.random(in: -amplitude...amplitude, using: &generator)
    }
}
