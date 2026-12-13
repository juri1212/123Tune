import Foundation
import Testing
import TuneDashCore
import TuneTrack

/// An iPhone in a mount: the car's forward, right and up in the iPhone's coordinates.
struct Mount {
    var forward: Vector3
    var right: Vector3
    var up: Vector3

    /// Portrait, screen facing the driver, upright.
    static let facingDriver = Mount(forward: Vector3(0, 0, -1), right: Vector3(1, 0, 0), up: Vector3(0, 1, 0))

    /// The same mount with the iPhone turned by `degrees` about its own x, y or z axis.
    func turned(_ degrees: Double, about axis: Int) -> Mount {
        let a = degrees * .pi / 180
        func rotate(_ v: Vector3) -> Vector3 {
            switch axis {
            case 0: Vector3(v.x, v.y * cos(a) - v.z * sin(a), v.y * sin(a) + v.z * cos(a))
            case 1: Vector3(v.x * cos(a) + v.z * sin(a), v.y, -v.x * sin(a) + v.z * cos(a))
            default: Vector3(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a), v.z)
            }
        }
        return Mount(forward: rotate(forward), right: rotate(right), up: rotate(up))
    }
}

/// A drive played to a meter: 50 motion updates and one GPS fix a second,
/// with engine shake on the accelerometer and noise on the GPS speed.
struct SimulatedDrive {
    /// Speed in m/s and turn rate in rad/s (positive turning left) at a time.
    var profile: (Double) -> (speed: Double, yawRate: Double)
    var mount = Mount.facingDriver
    private var seed: UInt64 = 42

    init(mount: Mount = .facingDriver, profile: @escaping (Double) -> (speed: Double, yawRate: Double) = SimulatedDrive.country) {
        self.mount = mount
        self.profile = profile
    }

    /// Pulls away, then winds through bends while speeding up and braking.
    static func country(_ t: Double) -> (speed: Double, yawRate: Double) {
        let speed = t < 10 ? 2 + 1.8 * t : 20 + 5 * sin(2 * .pi * t / 23)
        let yawRate = t < 10 ? 0 : 0.15 * sin(2 * .pi * t / 9)
        return (speed, yawRate)
    }

    /// The car's acceleration in g at a time: along it and toward the right.
    func expected(at t: Double) -> (longitudinal: Double, lateral: Double) {
        let h = 0.001
        let now = profile(t)
        let longitudinal = (profile(t + h).speed - profile(t - h).speed) / (2 * h)
        let right = -now.speed * now.yawRate
        return (longitudinal / GForceMeter.standardGravity, right / GForceMeter.standardGravity)
    }

    private mutating func noise() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 11) / Double(1 << 53) * 2 - 1
    }

    /// Feeds the meter from `start` to `end` seconds and returns the readings
    /// at each fix, with the expected average since the previous one.
    mutating func play(
        _ meter: inout GForceMeter, from start: Double = 0, to end: Double
    ) -> [(time: Double, reading: GForce?, expected: (longitudinal: Double, lateral: Double))] {
        var results: [(Double, GForce?, (Double, Double))] = []
        let rate = GForceMeter.sampleRate
        var sumLon = 0.0, sumLat = 0.0, count = 0.0
        var step = Int((start * rate).rounded())
        while Double(step) / rate <= end {
            let t = Double(step) / rate
            let e = expected(at: t)
            let shake = 0.3 * sin(2 * .pi * 27 * t) + 0.05 * noise()
            let acceleration = mount.forward * e.longitudinal + mount.right * e.lateral
                + mount.up * shake + mount.right * (0.1 * sin(2 * .pi * 31 * t))
            meter.addMotion(
                time: t, acceleration: acceleration, gravity: -mount.up,
                rotationRate: mount.up * profile(t).yawRate + Vector3(0.01, -0.01, 0.01) * noise()
            )
            sumLon += e.longitudinal
            sumLat += e.lateral
            count += 1
            if step % Int(rate) == 0, step > 0 {
                let speed = profile(t).speed + 0.1 * noise()
                let reading = meter.addFix(time: t, speed: speed)
                results.append((t, reading, (sumLon / count, sumLat / count)))
                sumLon = 0
                sumLat = 0
                count = 0
            }
            step += 1
        }
        return results.map { (time: $0.0, reading: $0.1, expected: (longitudinal: $0.2.0, lateral: $0.2.1)) }
    }
}

@Suite struct GForceMeterTests {
    static let mounts: [Mount] = [
        .facingDriver,
        // Tilted back and turned toward the driver's seat.
        Mount.facingDriver.turned(-25, about: 0).turned(20, about: 1),
        // Landscape.
        Mount.facingDriver.turned(90, about: 2),
        // Lying flat on the passenger seat, top pointing forward.
        Mount(forward: Vector3(0, 1, 0), right: Vector3(1, 0, 0), up: Vector3(0, 0, 1)),
        // Upside down in a cup holder, at an odd angle.
        Mount.facingDriver.turned(180, about: 2).turned(130, about: 1),
    ]

    @Test(arguments: mounts)
    func learnsWhichWayIsForward(mount: Mount) throws {
        var meter = GForceMeter()
        var drive = SimulatedDrive(mount: mount)
        let results = drive.play(&meter, to: 180)
        #expect(meter.isCalibrated)
        let forward = try #require(meter.forward(up: mount.up))
        #expect(forward.angle(to: mount.forward) < 5)

        // The last minute matches the car's acceleration, signs included.
        for result in results.suffix(60) {
            let reading = try #require(result.reading)
            #expect(abs(reading.lateral - result.expected.lateral) < 0.03)
            #expect(abs(reading.longitudinal - result.expected.longitudinal) < 0.03)
        }
    }

    @Test func rightHandBendAndBrakingHaveTheirSigns() throws {
        var meter = GForceMeter()
        var drive = SimulatedDrive()
        _ = drive.play(&meter, to: 120)
        // A right-hand bend while braking at 3 m/s², from the speed at 120 s.
        let speed = SimulatedDrive.country(120).speed
        drive.profile = { t in (speed: speed - 3 * (t - 120), yawRate: -0.3) }
        let results = drive.play(&meter, from: 120.02, to: 122)
        let reading = try #require(results.last?.reading)
        #expect(reading.lateral > 0.3)
        #expect(reading.longitudinal < -0.25)
        #expect(reading.lateralPeak >= reading.lateral)
        #expect(reading.longitudinalPeak <= reading.longitudinal)
    }

    @Test func givesNoReadingsBeforeItHasLearned() {
        var meter = GForceMeter()
        var drive = SimulatedDrive()
        // Pulling away: a few fixes to learn from, not enough yet.
        let results = drive.play(&meter, to: 8)
        #expect(meter.events > 0)
        #expect(results.allSatisfy { $0.reading == nil })
    }

    @Test func learnsNothingWhileStandingStill() {
        var meter = GForceMeter()
        var drive = SimulatedDrive(profile: { _ in (speed: 0, yawRate: 0) })
        _ = drive.play(&meter, to: 60)
        #expect(meter.events == 0)
        #expect(!meter.isCalibrated)
    }

    @Test func reusesTheCalibrationWhileTheMountIsUnchanged() throws {
        let mount = Mount.facingDriver.turned(-25, about: 0).turned(20, about: 1)
        var first = GForceMeter()
        var drive = SimulatedDrive(mount: mount)
        _ = drive.play(&first, to: 180)
        let calibration = try #require(first.calibration)

        var meter = GForceMeter(calibration: calibration)
        #expect(!meter.isCalibrated)
        // Standing at the start: readings from the first fix on.
        var parked = SimulatedDrive(mount: mount, profile: { _ in (speed: 0, yawRate: 0) })
        let results = parked.play(&meter, to: 3)
        #expect(meter.isCalibrated)
        let reading = try #require(results.first?.reading)
        #expect(abs(reading.lateral) < 0.02)
        #expect(abs(reading.longitudinal) < 0.02)
    }

    @Test func ignoresTheCalibrationAfterTheMountChanged() throws {
        var first = GForceMeter()
        var drive = SimulatedDrive()
        _ = drive.play(&first, to: 180)
        let calibration = try #require(first.calibration)

        var meter = GForceMeter(calibration: calibration)
        var moved = SimulatedDrive(mount: Mount.facingDriver.turned(45, about: 0))
        let results = moved.play(&meter, to: 5)
        #expect(results.allSatisfy { $0.reading == nil })
        #expect(!meter.isCalibrated)
    }

    @Test func startsOverWhenTheiPhoneIsMoved() {
        var meter = GForceMeter()
        var drive = SimulatedDrive()
        _ = drive.play(&meter, to: 120)
        #expect(meter.isCalibrated)

        // Tilted, as when it's taken out of the mount. (Turning it about the
        // vertical changes nothing gravity shows: then `forgetting` follows it.)
        drive.mount = Mount.facingDriver.turned(60, about: 0)
        let results = drive.play(&meter, from: 120.02, to: 130)
        #expect(meter.mountChanges == 1)
        #expect(!meter.isCalibrated)
        #expect(results.allSatisfy { $0.reading == nil })
    }

    @Test func aBriefTiltDropsOnlyThoseReadings() {
        var meter = GForceMeter()
        var drive = SimulatedDrive()
        _ = drive.play(&meter, to: 120)
        let mount = drive.mount
        drive.mount = mount.turned(40, about: 0)
        let tilted = drive.play(&meter, from: 120.02, to: 121)
        drive.mount = mount
        let back = drive.play(&meter, from: 121.02, to: 125)
        #expect(meter.mountChanges == 0)
        #expect(tilted.allSatisfy { $0.reading == nil })
        #expect(back.last?.reading != nil)
    }
    @Test func currentFollowsTheCarOnceItHasLearned() throws {
        var meter = GForceMeter()
        var drive = SimulatedDrive()
        _ = drive.play(&meter, from: 0, to: 5)
        #expect(meter.current == nil)
        _ = drive.play(&meter, from: 5.02, to: 120)

        // A steady right-hand bend while braking at 3 m/s².
        let speed = SimulatedDrive.country(120).speed
        drive.profile = { t in (speed: speed - 3 * (t - 120), yawRate: -0.3) }
        _ = drive.play(&meter, from: 120.02, to: 122)
        let current = try #require(meter.current)
        let expected = drive.expected(at: 122)
        #expect(abs(current.lateral - expected.lateral) < 0.04)
        #expect(abs(current.longitudinal - expected.longitudinal) < 0.04)
    }

    @Test func currentIsNilWhileTheiPhoneIsTilted() {
        var meter = GForceMeter()
        var drive = SimulatedDrive()
        _ = drive.play(&meter, to: 120)
        #expect(meter.current != nil)
        drive.mount = drive.mount.turned(40, about: 0)
        _ = drive.play(&meter, from: 120.02, to: 121)
        #expect(meter.current == nil)
    }
}
