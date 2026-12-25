#if DEBUG
import TuneTrack
import UIKit

/// Launch arguments that open a screen directly, so tests and screenshots needn't tap
/// their way there. Debug builds only; `tools/run-sim.sh` passes them:
/// - `-debug.show <screen>`: skip the launch screen and open this
/// - `-debug.demo YES`: run the demo engine
/// - `-debug.landscape YES`: turn the device on its side, or upright with `NO`
///
/// Settings kept in UserDefaults work as launch arguments too, such as `-dashboard.look german`.
enum DebugStart {
    enum Screen: String {
        case dashboard, arrange, connection, settings, navigation, recordings, replay
    }

    static let screen = UserDefaults.standard.string(forKey: "debug.show").flatMap(Screen.init)
    static let demo = UserDefaults.standard.bool(forKey: "debug.demo")
    /// A simulator stays the way it was turned last, so both ways can be asked for.
    static let landscape = UserDefaults.standard.string(forKey: "debug.landscape").map { $0 == "YES" }

    static var skipsLaunchScreen: Bool { screen != nil || demo }

    /// The newest recording. Without any, as in a new simulator, saves the sample drive first.
    static func recording(in recorder: DriveRecorder) -> Recording? {
        recorder.reload()
        if recorder.recordings.isEmpty, let sample = Bundle.main.url(forResource: "DemoDrive", withExtension: "gpx") {
            // The list takes the length from the file's last write.
            let start = Date.now.addingTimeInterval(-(DemoDrive.timeline?.duration ?? 0))
            let url = GPXFile.newURL(startingAt: start, isDemo: true)
            try? FileManager.default.copyItem(at: sample, to: url)
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: url.path)
            recorder.reload()
        }
        return recorder.recordings.first
    }

    static func rotate() {
        guard let landscape else { return }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .landscapeRight : .portrait))
        }
    }
}
#endif
