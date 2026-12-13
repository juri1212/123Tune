import CoreLocation
import CoreMotion
import Foundation
import TuneDashCore
import TuneTrack

/// The car's g-forces for recordings and the live G-force gauge, from the
/// iPhone's accelerometer and gyroscope (see `GForceMeter`, which learns from
/// the GPS fixes which way the car's forward is).
///
/// The sensors run while a drive records or the gauge is on screen. Reading
/// the motion sensors needs no permission. What was learned is kept for the
/// next drive and reused while the iPhone sits the same way in its mount.
///
/// The debug log gets the meter's progress every `logInterval`, so a shared
/// log shows how well it learns in a real car.
final class MotionTracker {
    /// What the gauge can show.
    enum Status: Equatable {
        /// The sensors aren't running.
        case off
        /// This device has no motion sensors.
        case unavailable
        /// Running, but it doesn't know yet which way is forward: that takes a
        /// little driving, speeding up, braking and turning.
        case learning
        case live
    }

    /// The car's g-forces about `displayRate` times a second while the gauge
    /// is shown, nil while the meter is learning.
    var onLive: ((GReading?) -> Void)?
    private(set) var status = Status.off

    private let manager = CMMotionManager()
    private var meter = GForceMeter()
    private var isRunning = false
    /// Why the sensors run.
    private var forRecording = false
    private var forDisplay = false
    private var wasCalibrated = false
    private var mountChanges = 0
    private var lastLogAt: Date?
    private var updates = 0
    /// Extremes since the last log line, and for the whole recording.
    private var recent = Extremes()
    private var drive = Extremes()
    private var readings = 0

    private static let calibrationKey = "motion.gForceCalibration"
    private static let logInterval: TimeInterval = 30
    /// How often the gauge gets a reading. The meter's filter passes nothing
    /// faster than 2 Hz, so this is plenty for a smooth ball.
    static let displayRate = 25.0

    /// Starts the motion updates for a recording.
    func start() {
        guard !forRecording else { return }
        forRecording = true
        recent = Extremes()
        drive = Extremes()
        readings = 0
        update()
    }

    /// Ends the recording's use of the sensors.
    func stop() {
        guard forRecording else { return }
        forRecording = false
        DebugLog.log(.motion, "Recording ended. \(readings) point(s) with g-forces"
            + (readings > 0 ? ", \(drive.description)" : "") + ". \(statusDescription)")
        update()
    }

    /// Runs the sensors for the G-force gauge while it's on screen.
    func setDisplay(_ shown: Bool) {
        guard shown != forDisplay else { return }
        forDisplay = shown
        update()
    }

    private func update() {
        let wanted = forRecording || forDisplay
        if wanted, !isRunning {
            startSensors()
        } else if !wanted, isRunning {
            stopSensors()
        }
    }

    /// Starts the motion updates, picking up what an earlier drive learned.
    private func startSensors() {
        guard manager.isDeviceMotionAvailable else {
            DebugLog.log(.motion, "No motion sensors: no g-forces")
            setStatus(.unavailable)
            return
        }
        let saved = Self.savedCalibration
        meter = GForceMeter(calibration: saved)
        wasCalibrated = false
        mountChanges = 0
        updates = 0
        lastLogAt = .now
        manager.deviceMotionUpdateInterval = 1 / GForceMeter.sampleRate
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            MainActor.assumeIsolated { self?.add(motion) }
        }
        isRunning = true
        setStatus(.learning)
        DebugLog.log(.motion, "Motion sensors started at \(Int(GForceMeter.sampleRate)) Hz for \(purpose)"
            + (saved != nil ? ", with forward as learned on an earlier drive if the iPhone sits the same way" : ", learning which way is forward"))
    }

    private func stopSensors() {
        manager.stopDeviceMotionUpdates()
        isRunning = false
        saveCalibration()
        setStatus(.off)
        DebugLog.log(.motion, "Motion sensors stopped. \(statusDescription)")
    }

    private var purpose: String {
        switch (forRecording, forDisplay) {
        case (true, true): "the recording and the G-force gauge"
        case (true, false): "the recording"
        default: "the G-force gauge"
        }
    }

    private func setStatus(_ status: Status) {
        guard status != self.status else { return }
        self.status = status
        if status != .live { onLive?(nil) }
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
            recent.add(reading)
            if forRecording {
                readings += 1
                drive.add(reading)
            }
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
        updates += 1
        guard forDisplay, updates % Int(GForceMeter.sampleRate / Self.displayRate) == 0 else { return }
        let current = meter.current
        setStatus(current != nil ? .live : .learning)
        onLive?(current)
    }

    private func noteChanges() {
        if meter.mountChanges != mountChanges {
            mountChanges = meter.mountChanges
            DebugLog.log(.motion, "The iPhone moved in the car: learning which way is forward again")
        }
        if meter.isCalibrated != wasCalibrated {
            wasCalibrated = meter.isCalibrated
            DebugLog.log(.motion, wasCalibrated ? "Learned which way is forward. \(statusDescription)" : "Lost track of which way is forward. \(statusDescription)")
            // Kept at once, so the gauge needn't learn again after the app is closed.
            if wasCalibrated { saveCalibration() }
        }
        if let lastLogAt, Date.now.timeIntervalSince(lastLogAt) >= Self.logInterval {
            self.lastLogAt = .now
            DebugLog.log(.motion, "Last \(Int(Self.logInterval)) s: \(recent.count > 0 ? recent.description : "no g-forces"). \(statusDescription)")
            recent = Extremes()
        }
    }

    /// `5 fixes learned from, agreement 0.83, forward 12° from out of the back`
    private var statusDescription: String {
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

    private func saveCalibration() {
        if let calibration = meter.calibration { Self.savedCalibration = calibration }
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
