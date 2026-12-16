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

    /// The g-forces fit the drive: cornering toward the way the track bends,
    /// braking where the speed drops, at a relaxed pace.
    @Test func gForcesMatchTheTrack() throws {
        let track = try GPX.read(contentsOf: Self.url)
        let timeline = try #require(TrackTimeline(track))
        #expect(timeline.hasGForce)
        let points = track.segments.flatMap { $0 }
        var agree = 0, disagree = 0
        for (i, point) in points.enumerated() {
            let g = try #require(point.gForce)
            for value in [g.lateral, g.longitudinal, g.lateralPeak, g.longitudinalPeak] {
                #expect(abs(value) <= 0.4)
            }
            #expect(abs(g.lateralPeak) >= abs(g.lateral) - 0.01)
            #expect(abs(g.longitudinalPeak) >= abs(g.longitudinal) - 0.01)
            // Standing for the whole second before the point.
            if point.speed == 0, i == 0 || points[i - 1].speed == 0 {
                #expect(abs(g.lateral) <= 0.01 && abs(g.longitudinal) <= 0.01)
            }
            // Turn rate from the GPS courses, positive to the right.
            if abs(g.lateral) >= 0.08, let rate = timeline.turnRate(atElapsed: timeline.elapsed[i]), abs(rate) >= 3 {
                if (rate > 0) == (g.lateral > 0) { agree += 1 } else { disagree += 1 }
            }
            if i > 0, let speed = point.speed, let before = points[i - 1].speed {
                let expected = (speed - before) / 9.80665
                #expect(abs(g.longitudinal - expected) <= 0.05)
            }
        }
        #expect(agree >= 20)
        #expect(disagree <= agree / 10)
        #expect(points.contains { ($0.gForce?.lateralPeak ?? 0) > 0.12 })
        #expect(points.contains { ($0.gForce?.lateralPeak ?? 0) < -0.12 })
        #expect(points.contains { ($0.gForce?.longitudinalPeak ?? 0) < -0.12 })
    }
}
