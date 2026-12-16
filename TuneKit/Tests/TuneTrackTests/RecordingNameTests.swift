import Foundation
import Testing
import TuneProtocol
import TuneTrack

struct RecordingNameTests {
    static let start = Date(timeIntervalSince1970: 1_796_108_112) // 2026-12-01T06:55:12Z

    @Test func demoRecordingsAreMarkedInTheName() {
        let drive = RecordingName.stem(startingAt: Self.start) + ".gpx"
        let demo = RecordingName.stem(startingAt: Self.start, isDemo: true) + ".gpx"
        #expect(demo == drive.replacingOccurrences(of: ".gpx", with: " (demo).gpx"))
        #expect(!RecordingName.isDemo(name: drive))
        #expect(RecordingName.isDemo(name: demo))
        // `newURL` adds a number when the name is taken.
        #expect(RecordingName.isDemo(name: demo.replacingOccurrences(of: ".gpx", with: " 2.gpx")))
        #expect(!RecordingName.isDemo(name: "Kesselberg (demo).gpx"))
    }

    @Test func startReadsFromEveryKindOfName() {
        for name in [
            RecordingName.stem(startingAt: Self.start) + ".gpx",
            RecordingName.stem(startingAt: Self.start) + " 2.gpx",
            RecordingName.stem(startingAt: Self.start, isDemo: true) + ".gpx",
            RecordingName.stem(startingAt: Self.start, isDemo: true) + " 3.gpx",
        ] {
            #expect(RecordingName.startDate(fromName: name) == Self.start, "\(name)")
        }
        #expect(RecordingName.startDate(fromName: "Morning run.gpx") == nil)
    }

    @Test func headerCarriesTheDemoType() throws {
        let gpx = GPX.header(creator: "TuneDash", name: "Demo drive", source: "TuneDash demo", type: GPX.demoType, time: Self.start)
        #expect(gpx.contains("    <src>TuneDash demo</src>\n    <type>demo</type>\n    <trkseg>"))
        #expect(!GPX.header(creator: "TuneDash", name: "x", source: nil, time: Self.start).contains("<type>"))
        // Still reads as a normal track.
        let point = TrackPoint(time: Self.start, latitude: 47.6, longitude: 11.3)
        let track = try GPX.read(Data((gpx + GPX.point(point) + GPX.footer).utf8))
        #expect(track.pointCount == 1)
    }
}

struct DemoClipTests {
    static let sampleStart = Date(timeIntervalSince1970: 1_700_000_000)
    static let recordingStart = Date(timeIntervalSince1970: 1_796_108_112)

    /// One point a second for five minutes, like the sample drive.
    static let timeline: TrackTimeline = {
        let points = (0..<300).map { second in
            TrackPoint(
                time: sampleStart.addingTimeInterval(Double(second)),
                latitude: 47.6 + Double(second) * 0.0001, longitude: 11.3, speed: 10
            )
        }
        return TrackTimeline(GPXTrack(segments: [points]))!
    }()

    @Test func aShortRecordingSavesOnlyWhatWasPlayed() throws {
        let clip = Self.timeline.clip(played: 4.3, startingAt: Self.recordingStart)
        #expect(clip.count == 5)
        // It starts when Record was tapped, not minutes earlier.
        #expect(clip.first?.time == Self.recordingStart)
        let last = try #require(clip.last)
        #expect(last.time.timeIntervalSince(Self.recordingStart) == 4)
        #expect(clip[1].latitude == Self.timeline.points[1].latitude)
    }

    @Test func stoppingAtOnceStillSavesTheFirstPoint() {
        let clip = Self.timeline.clip(played: 0, startingAt: Self.recordingStart)
        #expect(clip.count == 1)
        #expect(clip.first?.time == Self.recordingStart)
    }

    @Test func playingPastTheEndSavesTheWholeDrive() {
        let clip = Self.timeline.clip(played: 900, startingAt: Self.recordingStart)
        #expect(clip.count == 300)
        #expect(clip.last?.time == Self.recordingStart.addingTimeInterval(299))
    }
}
