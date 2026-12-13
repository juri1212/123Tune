import CoreLocation
import CoreMotion
import Foundation
import TuneDashCore
import TuneTrack

/// The car's g-forces for recordings, from the iPhone's accelerometer and
/// gyroscope (see `GForceMeter`, which learns from the GPS fixes which way the
/// car's forward is).
///
/// Runs only while a drive records. Reading the motion sensors needs no
/// permission. What was learned is kept for the next drive and reused while
/// the iPhone sits the same way in its mount.
///
/// The debug log gets the meter's progress every `logInterval`, so a shared
/// log shows how well it learns in a real car.
final class MotionTracker {
    private let manager = CMMotionManager()
    private var meter = GForceMeter()
    private(set) var isRunning = false
    private var wasCalibrated = false
    private var mountChanges = 0
    private var lastLogAt: Date?
    /// Extremes since the last log line, and for the whole recording.
    private var recent = Extremes()
    private var drive = Extremes()
    private var readings = 0

    private static let calibrationKey = "motion.gForceCalibration"
    private static let logInterval: TimeInterval = 30

    /// Starts the motion updates, picking up what an earlier drive learned.
    func start() {
        guard !isRunning else { return }
        guard manager.isDeviceMotionAvailable else {
            DebugLog.log(.motion, "No motion sensors: the recording has no g-forces")
            return
        }
        let saved = Self.savedCalibration
        meter = GForceMeter(calibration: saved)
        wasCalibrated = false
        mountChanges = 0
        recent = Extremes()
        drive = Extremes()
        readings = 0
        lastLogAt = .now
        manager.deviceMotionUpdateInterval = 1 / GForceMeter.sampleRate
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            MainActor.assumeIsolated { self?.add(motion) }
        }
        isRunning = true
        DebugLog.log(.motion, "Motion sensors started at \(Int(GForceMeter.sampleRate)) Hz"
            + (saved != nil ? ", with forward as learned on an earlier drive if the iPhone sits the same way" : ", learning which way is forward"))
    }

    func stop() {
        guard isRunning else { return }
        manager.stopDeviceMotionUpdates()
        isRunning = false
        if let calibration = meter.calibration { Self.savedCalibration = calibration }
        DebugLog.log(.motion, "Motion sensors stopped. \(readings) point(s) with g-forces"
            + (readings > 0 ? ", \(drive.description)" : "") + ". \(status)")
    }

    /// The car's g-forces since the previous fix, nil until the meter has
    /// learned which way is forward.
    func reading(at fix: CLLocation) -> GForce? {
        guard isRunning else { return nil }
        // Core Motion times count from the system's start, GPS times are dates.
        let time = ProcessInfo.processInfo.systemUptime - Date.now.timeIntervalSince(fix.timestamp)
        let reliable = fix.speed >= 0 && fix.horizontalAccuracy >= 0 && fix.horizontalAccuracy <= 50
            && (fix.speedAccuracy < 0 || fix.speedAccuracy <= 2)
        let reading = meter.addFix(time: time, speed: reliable ? fix.speed : nil)
        if let reading {
            readings += 1
            recent.add(reading)
            drive.add(reading)
        }
        noteChanges()
        return reading
    }

    private func add(_ motion: CMDeviceMotion) {
        // Core Motion's user acceleration points against the movement: the
        // accelerometer reads -1 g on z lying face up. The meter wants the
        // direction the iPhone accelerates in. (Got the wrong way round, the
        // learned forward would just come out turned by 180°.)
        let a = motion.userAcceleration, g = motion.gravity, r = motion.rotationRate
        meter.addMotion(
            time: motion.timestamp,
            acceleration: Vector3(-a.x, -a.y, -a.z),
            gravity: Vector3(g.x, g.y, g.z),
            rotationRate: Vector3(r.x, r.y, r.z)
        )
    }

    private func noteChanges() {
        if meter.mountChanges != mountChanges {
            mountChanges = meter.mountChanges
            DebugLog.log(.motion, "The iPhone moved in the car: learning which way is forward again")
        }
        if meter.isCalibrated != wasCalibrated {
            wasCalibrated = meter.isCalibrated
            DebugLog.log(.motion, wasCalibrated ? "Learned which way is forward. \(status)" : "Lost track of which way is forward. \(status)")
        }
        if let lastLogAt, Date.now.timeIntervalSince(lastLogAt) >= Self.logInterval {
            self.lastLogAt = .now
            DebugLog.log(.motion, "Last \(Int(Self.logInterval)) s: \(recent.count > 0 ? recent.description : "no g-forces"). \(status)")
            recent = Extremes()
        }
    }

    /// `5 fixes learned from, agreement 0.83, forward 12° from out of the back`
    private var status: String {
        var text = "\(meter.events) fix(es) learned from, agreement \(String(format: "%.2f", meter.coherence))"
        if let calibration = meter.calibration {
            // How far the mount turns the iPhone from facing straight back at the driver.
            let up = -calibration.down
            let back = Vector3(0, 0, -1).removingComponent(along: up)
            if back.length >= 0.3 {
                text += String(format: ", forward %.0f° from straight out of the back", calibration.forward.angle(to: back))
            }
        }
        return text
    }

    private static var savedCalibration: GForceMeter.Calibration? {
        get {
            UserDefaults.standard.data(forKey: calibrationKey)
                .flatMap { try? JSONDecoder().decode(GForceMeter.Calibration.self, from: $0) }
        }
        set {
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: calibrationKey)
        }
    }
}

/// The strongest g-forces seen over a stretch, for the debug log.
private struct Extremes {
    var left = 0.0, right = 0.0, braking = 0.0, accelerating = 0.0
    var count = 0

    mutating func add(_ g: GForce) {
        count += 1
        right = max(right, g.lateralPeak)
        left = min(left, g.lateralPeak)
        accelerating = max(accelerating, g.longitudinalPeak)
        braking = min(braking, g.longitudinalPeak)
    }

    var description: String {
        String(format: "peaks %.2f g left, %.2f g right, %.2f g braking, %.2f g accelerating", -left, right, -braking, accelerating)
    }
}
