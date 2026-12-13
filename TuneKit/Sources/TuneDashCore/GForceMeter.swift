import Foundation
import TuneTrack

/// A vector in the iPhone's coordinates: x to the right of the screen, y to
/// its top, z out of the screen toward the viewer.
public struct Vector3: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = Vector3(0, 0, 0)

    public static func + (a: Vector3, b: Vector3) -> Vector3 { Vector3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: Vector3, b: Vector3) -> Vector3 { Vector3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: Vector3, k: Double) -> Vector3 { Vector3(a.x * k, a.y * k, a.z * k) }
    public static prefix func - (a: Vector3) -> Vector3 { Vector3(-a.x, -a.y, -a.z) }

    public func dot(_ b: Vector3) -> Double { x * b.x + y * b.y + z * b.z }
    public func cross(_ b: Vector3) -> Vector3 {
        Vector3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x)
    }
    public var length: Double { dot(self).squareRoot() }
    /// Nil for a vector too short to have a direction.
    public var normalized: Vector3? {
        let length = length
        return length > 1e-9 ? self * (1 / length) : nil
    }

    /// The part of this vector at right angles to the unit vector `axis`.
    public func removingComponent(along axis: Vector3) -> Vector3 {
        self - axis * dot(axis)
    }

    /// The angle to `b` in degrees.
    public func angle(to b: Vector3) -> Double {
        guard let a = normalized, let b = b.normalized else { return 0 }
        return acos(min(max(a.dot(b), -1), 1)) * 180 / .pi
    }
}

/// Turns the iPhone's motion sensors into the car's g-forces: sideways
/// (lateral) and along the car (longitudinal).
///
/// The iPhone sits in a mount at an angle nobody tells the app, so the meter
/// learns which way the car's forward is. Gravity gives the horizontal plane.
/// Within it, between two GPS fixes, the car's acceleration is known in the
/// car's own terms: along the car from the change in GPS speed, sideways from
/// the speed times the gyroscope's yaw rate (which doesn't depend on how the
/// iPhone is mounted). Comparing that with what the accelerometer measured in
/// the iPhone's terms gives the angle between the two (a 2D Procrustes fit,
/// weighted toward the larger accelerations), refined with each fix. Until it
/// has seen `readyEvents` fixes with enough acceleration that agree well, it
/// gives no readings: better none than ones along the wrong axis.
///
/// When the iPhone is tilted by more than `mountChangeAngle` for
/// `mountChangeTime`, as when it's taken out of the mount, it starts over. A
/// `Calibration` can be kept between drives and is reused while the iPhone
/// sits the same way.
///
/// Times are seconds on one monotonic clock, such as the system uptime that
/// Core Motion uses; GPS fix times must be converted to it.
public struct GForceMeter: Sendable {
    /// What the meter has learned, to keep between drives.
    public struct Calibration: Codable, Equatable, Sendable {
        /// Down in the iPhone's coordinates when it was learned: how the
        /// iPhone sits in its mount.
        public var down: Vector3
        /// The car's forward in the iPhone's coordinates, horizontal.
        public var forward: Vector3
        /// The weighted sum of the fixes' agreement with `forward`.
        public var agreement: Double
        /// The weighted sum of the fixes' strength. `agreement / evidence`
        /// is 1 when every fix pointed the same way.
        public var evidence: Double
        /// Fixes that went into it.
        public var events: Int

        public init(down: Vector3, forward: Vector3, agreement: Double, evidence: Double, events: Int) {
            self.down = down
            self.forward = forward
            self.agreement = agreement
            self.evidence = evidence
            self.events = events
        }

        /// From 0 (the fixes disagree) to 1 (all point the same way).
        public var coherence: Double { evidence > 0 ? agreement / evidence : 0 }
    }

    /// Motion updates per second the filter is made for.
    public static let sampleRate = 50.0
    /// The low-pass filter's cutoff in Hz: a car's g-forces change slower,
    /// the engine's and the road's shaking faster.
    public static let cutoff = 2.0
    /// How much motion is kept, in seconds, to match it with GPS fixes.
    public static let window: TimeInterval = 5
    /// Below this GPS speed, in m/s, a fix doesn't count toward learning:
    /// GPS speed is too noisy then.
    public static let minimumSpeed = 3.0
    /// A fix counts toward learning only if the car's acceleration, as GPS
    /// and gyroscope see it, is at least this, in g.
    public static let minimumSignal = 0.05
    /// Fixes needed before the meter gives readings.
    public static let readyEvents = 10
    /// How well those fixes must agree (see `Calibration.coherence`).
    public static let readyCoherence = 0.6
    /// Each new fix that counts keeps this much of the earlier ones' weight,
    /// so the meter follows an iPhone turned in its mount.
    public static let forgetting = 0.97
    /// Tilting the iPhone by more than this many degrees …
    public static let mountChangeAngle = 20.0
    /// … for this many seconds starts learning over.
    public static let mountChangeTime: TimeInterval = 2
    /// A saved calibration is reused if the iPhone is within this many degrees of how it sat then.
    public static let restoreAngle = 10.0
    /// Standard gravity in m/s².
    public static let standardGravity = 9.80665

    private struct Sample {
        let time: TimeInterval
        /// Filtered acceleration in g.
        let acceleration: Vector3
        let down: Vector3
        /// Turn rate about the vertical in rad/s, positive turning left.
        let yawRate: Double
    }

    private var filter = VectorFilter(cutoff: cutoff, sampleRate: sampleRate)
    private var samples: [Sample] = []
    /// Down when learning started. Nil before the first motion update.
    private var referenceDown: Vector3?
    /// The horizontal direction the angle is measured from.
    private var reference = Vector3(0, 0, -1)
    /// Weighted sums of cos and sin of the angle from `reference` to forward.
    private var sumCos = 0.0
    private var sumSin = 0.0
    private var evidence = 0.0
    public private(set) var events = 0
    /// How often learning started over because the iPhone moved in the car.
    public private(set) var mountChanges = 0
    private var saved: Calibration?
    private var tiltedSince: TimeInterval?
    private var lastFix: (time: TimeInterval, speed: Double?)?

    /// - Parameter calibration: one saved from an earlier drive, used if the
    ///   iPhone still sits the same way.
    public init(calibration: Calibration? = nil) {
        saved = calibration
    }

    /// From 0 (the fixes disagree) to 1 (all point the same way).
    public var coherence: Double { evidence > 0 ? (sumCos * sumCos + sumSin * sumSin).squareRoot() / evidence : 0 }

    /// True once the meter knows the car's forward well enough to give readings.
    public var isCalibrated: Bool {
        events >= Self.readyEvents && coherence >= Self.readyCoherence
    }

    /// What was learned, to keep for the next drive; nil until calibrated.
    public var calibration: Calibration? {
        guard isCalibrated, let referenceDown, let forward = forward(up: -referenceDown) else { return nil }
        return Calibration(
            down: referenceDown, forward: forward,
            agreement: (sumCos * sumCos + sumSin * sumSin).squareRoot(), evidence: evidence, events: events
        )
    }

    /// The car's forward in the iPhone's coordinates while it's held with `up`
    /// (the opposite of gravity) pointing up; nil before anything was learned.
    public func forward(up: Vector3) -> Vector3? {
        guard evidence > 0, let (b1, b2) = basis(up: up) else { return nil }
        let angle = atan2(sumSin, sumCos)
        return b1 * cos(angle) + b2 * sin(angle)
    }

    /// The car's g-forces at the latest motion update, low-pass filtered,
    /// for a live display; nil until calibrated and while the iPhone is
    /// tilted away from how it sits in its mount.
    public var current: GReading? {
        guard isCalibrated, let sample = samples.last, let referenceDown,
              sample.down.angle(to: referenceDown) <= Self.mountChangeAngle,
              let forward = forward(up: -sample.down)
        else { return nil }
        let right = forward.cross(-sample.down)
        return GReading(lateral: sample.acceleration.dot(right), longitudinal: sample.acceleration.dot(forward))
    }

    /// Adds a motion update.
    ///
    /// - Parameters:
    ///   - acceleration: the iPhone's acceleration without gravity, in g, in
    ///     the direction it accelerates (Core Motion's `userAcceleration`
    ///     points the other way).
    ///   - gravity: the direction of gravity, toward the ground.
    ///   - rotationRate: in rad/s, about the iPhone's axes (right-hand rule).
    public mutating func addMotion(
        time: TimeInterval, acceleration: Vector3, gravity: Vector3, rotationRate: Vector3
    ) {
        guard let down = gravity.normalized else { return }
        let filtered = filter.apply(acceleration)
        samples.append(Sample(time: time, acceleration: filtered, down: down, yawRate: rotationRate.dot(-down)))
        if let first = samples.firstIndex(where: { $0.time >= time - Self.window }), first > 0 {
            samples.removeFirst(first)
        }
        checkMount(down: down, at: time)
    }

    /// Adds a GPS fix and returns the car's g-forces since the previous one,
    /// nil until calibrated or without motion updates in between.
    ///
    /// - Parameter speed: the fix's speed in m/s, nil if it has none or it's
    ///   unreliable. Fixes without one aren't used for learning.
    public mutating func addFix(time: TimeInterval, speed: Double?) -> GForce? {
        if let lastFix, time <= lastFix.time { return nil }
        let previous = lastFix
        lastFix = (time, speed)
        let start = previous?.time ?? -.infinity
        let interval = samples.filter { $0.time > start && $0.time <= time }
        guard !interval.isEmpty else { return nil }
        // While the iPhone is being moved, its readings aren't the car's.
        guard let referenceDown,
              interval.allSatisfy({ $0.down.angle(to: referenceDown) <= Self.mountChangeAngle })
        else { return nil }
        if let previous { learn(from: interval, previous: previous, time: time, speed: speed) }
        guard isCalibrated else { return nil }

        var lateral = 0.0, longitudinal = 0.0
        var lateralPeak = 0.0, longitudinalPeak = 0.0
        for sample in interval {
            guard let forward = forward(up: -sample.down) else { return nil }
            let right = forward.cross(-sample.down)
            let lat = sample.acceleration.dot(right)
            let lon = sample.acceleration.dot(forward)
            lateral += lat
            longitudinal += lon
            if abs(lat) > abs(lateralPeak) { lateralPeak = lat }
            if abs(lon) > abs(longitudinalPeak) { longitudinalPeak = lon }
        }
        let count = Double(interval.count)
        return GForce(
            lateral: lateral / count, longitudinal: longitudinal / count,
            lateralPeak: lateralPeak, longitudinalPeak: longitudinalPeak
        )
    }

    // MARK: - Learning

    /// Compares the acceleration measured between two fixes with the one GPS
    /// and gyroscope give in the car's terms.
    private mutating func learn(
        from interval: [Sample], previous: (time: TimeInterval, speed: Double?), time: TimeInterval, speed: Double?
    ) {
        let dt = time - previous.time
        guard let v0 = previous.speed, let v1 = speed, (0.5...2.5).contains(dt),
              min(v0, v1) >= Self.minimumSpeed,
              Double(interval.count) >= dt * Self.sampleRate * 0.4
        else { return }

        // Measured, in the reference basis.
        var m1 = 0.0, m2 = 0.0, yawRate = 0.0
        for sample in interval {
            guard let (b1, b2) = basis(up: -sample.down) else { return }
            m1 += sample.acceleration.dot(b1)
            m2 += sample.acceleration.dot(b2)
            yawRate += sample.yawRate
        }
        let count = Double(interval.count)
        m1 /= count
        m2 /= count
        yawRate /= count

        // Expected, in the car's terms: along it from the speed change,
        // toward the right from speed times turn rate (turning left is a
        // positive yaw rate and pushes the car to the left).
        let e1 = (v1 - v0) / dt / Self.standardGravity
        let e2 = -(v0 + v1) / 2 * yawRate / Self.standardGravity
        let expected = (e1 * e1 + e2 * e2).squareRoot()
        guard expected >= Self.minimumSignal else { return }
        let measured = (m1 * m1 + m2 * m2).squareRoot()

        sumCos = sumCos * Self.forgetting + (e1 * m1 + e2 * m2)
        sumSin = sumSin * Self.forgetting + (e1 * m2 - e2 * m1)
        evidence = evidence * Self.forgetting + expected * measured
        events += 1
    }

    /// The reference direction, made horizontal for `up`, and the direction
    /// to its right.
    private func basis(up: Vector3) -> (Vector3, Vector3)? {
        guard let b1 = reference.removingComponent(along: up).normalized else { return nil }
        return (b1, b1.cross(up))
    }

    // MARK: - Mount

    private mutating func checkMount(down: Vector3, at time: TimeInterval) {
        guard let referenceDown else {
            if let saved, saved.down.angle(to: down) <= Self.restoreAngle {
                restore(saved)
            } else {
                startOver(down: down)
            }
            saved = nil
            return
        }
        guard referenceDown.angle(to: down) > Self.mountChangeAngle else {
            tiltedSince = nil
            return
        }
        guard let since = tiltedSince else {
            tiltedSince = time
            return
        }
        if time - since >= Self.mountChangeTime {
            startOver(down: down)
            // Measured the old way round.
            samples.removeAll()
            mountChanges += 1
        }
    }

    private mutating func restore(_ calibration: Calibration) {
        referenceDown = calibration.down
        reference = calibration.forward
        // Half weight, so this drive's fixes count for more.
        sumCos = calibration.agreement / 2
        sumSin = 0
        evidence = calibration.evidence / 2
        events = calibration.events
    }

    /// Forgets what was learned. The first guess for forward is out of the
    /// back of the iPhone, as in a mount facing the driver, or toward its top
    /// when it lies flat.
    private mutating func startOver(down: Vector3) {
        referenceDown = down
        let up = -down
        let back = Vector3(0, 0, -1)
        reference = back.removingComponent(along: up).length >= 0.3 ? back : Vector3(0, 1, 0)
        sumCos = 0
        sumSin = 0
        evidence = 0
        events = 0
        tiltedSince = nil
    }
}

/// A second-order Butterworth low-pass filter on each axis.
private struct VectorFilter: Sendable {
    private let b0: Double, b1: Double, b2: Double, a1: Double, a2: Double
    private var z1 = Vector3.zero
    private var z2 = Vector3.zero
    private var started = false

    init(cutoff: Double, sampleRate: Double) {
        let w0 = 2 * Double.pi * cutoff / sampleRate
        let alpha = sin(w0) / (2 * 0.5.squareRoot())
        let a0 = 1 + alpha
        b0 = (1 - cos(w0)) / 2 / a0
        b1 = (1 - cos(w0)) / a0
        b2 = b0
        a1 = -2 * cos(w0) / a0
        a2 = (1 - alpha) / a0
    }

    mutating func apply(_ x: Vector3) -> Vector3 {
        if !started {
            // Start settled on the first value instead of ringing up from zero.
            started = true
            z2 = x * (b2 - a2)
            z1 = x * (b1 - a1) + z2
        }
        let y = x * b0 + z1
        z1 = x * b1 - y * a1 + z2
        z2 = x * b2 - y * a2
        return y
    }
}
