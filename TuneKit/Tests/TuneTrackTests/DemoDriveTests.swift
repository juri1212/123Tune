import Foundation
import Testing
import TuneTrack

/// The sample drive the app's demo mode saves (`tools/make-demo-drive.py`).
/// The app rewrites it point by point, so it has to read back whole.
struct DemoDriveTests {
    private static let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../../TuneDash/Demo/DemoDrive.gpx")
        .standardizedFileURL

    @Test func readsAsOneCompleteDrive() throws {
        let track = try GPX.read(contentsOf: Self.url)
        #expect(!track.isTruncated)
        #expect(track.segments.count == 1)
        let points = track.segments.flatMap { $0 }
        // A few minutes at one point a second.
        #expect((120...600).contains(points.count))
        for (previous, point) in zip(points, points.dropFirst()) {
            #expect(point.time.timeIntervalSince(previous.time) == 1)
        }
        #expect(points.first?.speed == 0)
        #expect(points.last?.speed == 0)
        #expect(points.allSatisfy { (0...17).contains($0.speed ?? -1) })
        for point in points {
            let ignition = try #require(point.ignition)
            #expect((700...4650).contains(ignition.rpm ?? -1))
            #expect((0...45).contains(ignition.advance ?? -1))
            #expect((15...100).contains(ignition.manifoldPressure ?? -1))
            #expect((12...15).contains(ignition.voltage ?? 0))
            #expect(ignition.tuningMode == false)
        }
    }
}
