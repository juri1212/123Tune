import Foundation
import TuneTrack

/// The sample drive that comes with the app (`tools/make-demo-drive.py`): a few
/// minutes up the Kesselberg hairpins at one point a second, with simulated
/// speed and ignition readings. A demo recording plays it on the gauges and
/// saves the part that was played.
enum DemoDrive {
    /// Read once; nil if the file is missing or doesn't read.
    static let timeline: TrackTimeline? = {
        do {
            guard let url = Bundle.main.url(forResource: "DemoDrive", withExtension: "gpx") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return TrackTimeline(try GPX.read(contentsOf: url))
        } catch {
            DebugLog.log(.recording, "Couldn't read the demo drive: \(DebugLog.describe(error))")
            return nil
        }
    }()
}
