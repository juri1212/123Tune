import CoreLocation
import Foundation
import Observation

/// GPS fixes for the speed readout, drive recordings and navigation.
///
/// It never asks for permission by itself: the prompt appears only when the
/// user taps the speed readout or Record, or opens navigation. Once allowed,
/// it runs while the app is in the foreground. iOS pauses it in the
/// background, except while a drive is recording (`keepsRunningInBackground`).
///
/// Coordinates stay out of the debug log.
@Observable
final class LocationTracker: NSObject {
    enum Access: Equatable {
        case notDetermined
        /// Turned off for TuneDash, or for the whole iPhone.
        case denied
        /// Allowed, but only approximate, which is too coarse for speed or a track.
        case approximate
        case allowed
    }

    private(set) var access: Access = .notDetermined
    /// The latest fix, or nil if none arrived in the last few seconds.
    private(set) var current: CLLocation?

    /// Called for every fix, on the main thread.
    @ObservationIgnored var onLocation: ((CLLocation) -> Void)?
    /// Called when `access` changes, on the main thread.
    @ObservationIgnored var onAccessChange: ((Access) -> Void)?
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var isUpdating = false
    @ObservationIgnored private var loggedFirstFix = false
    @ObservationIgnored private var runsInBackground = false

    /// A fix this old no longer counts as the current speed.
    static let maxAge: TimeInterval = 4

    /// Ground speed in m/s, nil without a fix or when the fix has no speed.
    var speed: Double? {
        guard let current, current.speed >= 0 else { return nil }
        return current.speed
    }

    /// Picks up a permission given earlier and starts updates. Doesn't prompt.
    func resume() {
        _ = ensureManager()
    }

    /// Asks for permission the first time, and starts updates once allowed.
    func requestAccess() {
        let manager = ensureManager()
        if manager.authorizationStatus == .notDetermined {
            DebugLog.log(.gps, "Asking for location permission")
            manager.requestWhenInUseAuthorization()
        }
    }

    /// Keeps the updates coming while the user is in another app, such as to
    /// answer a message during a recording. iOS shows the location indicator
    /// in the status bar meanwhile. "While Using the App" permission is enough,
    /// because the updates started while the app was open.
    ///
    /// Only for recordings: otherwise the GPS would keep draining the battery
    /// after the user leaves the app.
    func keepsRunningInBackground(_ enabled: Bool) {
        guard enabled != runsInBackground else { return }
        runsInBackground = enabled
        DebugLog.log(.gps, enabled ? "Location updates continue in the background" : "Location updates pause in the background")
        if let manager { applyBackgroundMode(to: manager) }
    }

    /// Drops a fix that has grown old, so the speed doesn't freeze when the
    /// GPS loses reception. The dashboard calls this once a second.
    func expireStale() {
        if let current, Date.now.timeIntervalSince(current.timestamp) > Self.maxAge {
            self.current = nil
        }
    }

    private func ensureManager() -> CLLocationManager {
        if let manager { return manager }
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        applyBackgroundMode(to: manager)
        self.manager = manager
        // The delegate reports the current authorization right after this.
        return manager
    }

    private func applyBackgroundMode(to manager: CLLocationManager) {
        // Needs `location` in UIBackgroundModes (Info.plist), or this traps.
        manager.allowsBackgroundLocationUpdates = runsInBackground
        manager.showsBackgroundLocationIndicator = runsInBackground
    }

    private func update(from manager: CLLocationManager) {
        let access: Access = switch manager.authorizationStatus {
        case .notDetermined: .notDetermined
        case .authorizedAlways, .authorizedWhenInUse:
            manager.accuracyAuthorization == .fullAccuracy ? .allowed : .approximate
        default: .denied
        }
        let accessChanged = access != self.access
        if accessChanged {
            DebugLog.log(.gps, "Location access: \(access)")
            self.access = access
        }

        let shouldUpdate = access == .allowed || access == .approximate
        if shouldUpdate, !isUpdating {
            manager.startUpdatingLocation()
            isUpdating = true
            DebugLog.log(.gps, "Location updates started")
        } else if !shouldUpdate, isUpdating {
            manager.stopUpdatingLocation()
            isUpdating = false
            current = nil
            DebugLog.log(.gps, "Location updates stopped")
        }
        if accessChanged { onAccessChange?(access) }
    }
}

extension LocationTracker: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        update(from: manager)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for location in locations {
            if !loggedFirstFix {
                loggedFirstFix = true
                DebugLog.log(.gps, String(format: "First fix: accuracy %.0f m, speed %@",
                                          location.horizontalAccuracy,
                                          location.speed >= 0 ? String(format: "%.1f m/s", location.speed) : "unknown"))
            }
            onLocation?(location)
        }
        if let last = locations.last, Date.now.timeIntervalSince(last.timestamp) <= Self.maxAge {
            current = last
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // locationUnknown is temporary: Core Location keeps trying.
        if (error as? CLError)?.code == .locationUnknown { return }
        DebugLog.log(.gps, "Location error: \(DebugLog.describe(error))")
    }
}
