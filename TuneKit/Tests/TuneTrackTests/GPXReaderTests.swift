import Foundation
import Testing
import TuneProtocol
@testable import TuneTrack

struct GPXReaderTests {
    static let start = GPXTests.start

    /// What the writer writes, the reader reads back, to the writer's precision.
    @Test func readsWhatTheRecorderWrites() throws {
        let points: [TrackPoint] = (0..<4).map { (i: Int) -> TrackPoint in
            let elevation: Double? = i == 0 ? nil : 519.4
            let speed: Double? = i == 3 ? nil : 13.89
            let ignition: LiveData? = i == 2 ? nil : GPXTests.cruising
            return TrackPoint(
                time: Self.start.addingTimeInterval(Double(i) + 0.25), latitude: 48.1374 + Double(i) * 0.0001, longitude: 11.5755,
                elevation: elevation, speed: speed, course: 271, ignition: ignition
            )
        }
        let xml = GPXTests.track(points, breakAfter: 1)
        let track = try GPX.read(Data(xml.utf8))

        #expect(track.name == "Drive 1 Dec")
        #expect(!track.isTruncated)
        #expect(track.segments.map(\.count) == [2, 2])
        let read = track.segments.flatMap { $0 }
        #expect(read.map(\.time) == points.map(\.time))
        #expect(read.map(\.latitude) == points.map(\.latitude))
        #expect(read.map { $0.elevation } == points.map { $0.elevation })
        #expect(read.map { $0.speed } == [13.89, 13.89, 13.89, nil])
        #expect(read[0].course == 271)
        #expect(read[2].ignition == nil)

        let live = try #require(read.first?.ignition)
        #expect(live.rpm == 2450)
        #expect(live.advance == 24.4)
        #expect(live.manifoldPressure == 65)
        #expect(live.temperature == 41)
        #expect(live.voltage == 13.88)
        #expect(live.coilCurrent == 4.39)
        #expect(live.tuningMode == false)
    }

    /// Another app's GPX 1.0 file: speed in the point, a waypoint and a route
    /// to skip, a point without a time and one going back in time.
    @Test func readsTheGForces() throws {
        let g = GForce(lateral: 0.42, longitudinal: -0.31, lateralPeak: 0.55, longitudinalPeak: -0.48)
        let points = [
            TrackPoint(time: Self.start, latitude: 1, longitude: 2, ignition: GPXTests.cruising, gForce: g),
            // Without ignition data, the sensors still count.
            TrackPoint(time: Self.start + 1, latitude: 1, longitude: 2, gForce: GForce(lateral: -0.004, longitudinal: 0, lateralPeak: 0.01, longitudinalPeak: 0)),
            TrackPoint(time: Self.start + 2, latitude: 1, longitude: 2),
        ]
        let xml = GPXTests.track(points)
        #expect(xml.contains("<tune:gforce>"))
        #expect(xml.contains("<tune:lateral>0.42</tune:lateral>"))
        let read = try GPX.read(Data(xml.utf8)).segments.flatMap { $0 }
        #expect(read[0].gForce == g)
        #expect(read[0].ignition?.rpm == 2450)
        #expect(read[1].gForce == GForce(lateral: 0, longitudinal: 0, lateralPeak: 0.01, longitudinalPeak: 0))
        #expect(read[1].ignition == nil)
        #expect(read[2].gForce == nil)
    }

    @Test func readsOtherAppsFiles() throws {
        let xml = """
        <?xml version="1.0"?>
        <gpx version="1.0" creator="Other" xmlns="http://www.topografix.com/GPX/1/0">
          <wpt lat="1" lon="1"><time>2026-01-01T00:00:00Z</time></wpt>
          <trk>
            <name>Sunday run</name>
            <trkseg>
              <trkpt lat="52.0" lon="13.0"><time>2026-06-01T10:00:00Z</time><speed>10.5</speed><course>90</course></trkpt>
              <trkpt lat="52.001" lon="13.0"><ele>40</ele></trkpt>
              <trkpt lat="52.002" lon="13.0"><time>2026-06-01T10:00:02+02:00</time></trkpt>
              <trkpt lat="52.003" lon="13.0"><time>2026-06-01T10:00:04.5Z</time><extensions><temp>30</temp></extensions></trkpt>
            </trkseg>
          </trk>
        </gpx>
        """
        let track = try GPX.read(Data(xml.utf8))
        #expect(track.name == "Sunday run")
        let points = try #require(track.segments.first)
        #expect(points.count == 2)
        #expect(points[0].speed == 10.5)
        #expect(points[0].course == 90)
        #expect(points[1].time == Date(timeIntervalSince1970: 1_780_308_004.5))
        // A `temp` outside TuneDash's namespace isn't the ignition's.
        #expect(points[1].ignition == nil)
    }

    @Test func keepsThePointsOfACutOffFile() throws {
        let points = (0..<3).map {
            TrackPoint(time: Self.start.addingTimeInterval(Double($0)), latitude: 1, longitude: 2, ignition: GPXTests.cruising)
        }
        let full = GPXTests.track(points)
        let cut = String(full.dropLast(GPX.footer.count + 60))
        let track = try GPX.read(Data(cut.utf8))
        #expect(track.isTruncated)
        #expect(track.pointCount == 2)
    }

    /// A drive recorded in a garage: no fix at all, only the ignition's readings.
    @Test func readsADriveWithoutPosition() throws {
        let track = try GPX.read(Data(GPXTests.partialDrive(points: 0, samples: 3, points: 0).utf8))
        #expect(!track.hasPosition)
        #expect(track.segments.isEmpty)
        #expect(track.samples.map(\.time) == [0, 1, 2].map { Self.start.addingTimeInterval($0) })
        #expect(track.samples[0].ignition.advance == 24.4)
        #expect(track.samples[0].ignition.rpm == 2450)
        #expect(track.samples[0].ignition.voltage == 13.88)
    }

    /// GPS lost in a tunnel: two segments, and the readings in between.
    @Test func readsADriveWithPartialPosition() throws {
        let track = try GPX.read(Data(GPXTests.partialDrive(points: 2, samples: 3, points: 2).utf8))
        #expect(track.hasPosition)
        #expect(track.segments.map(\.count) == [2, 2])
        #expect(track.samples.map(\.time) == [2, 3, 4].map { Self.start.addingTimeInterval($0) })
        #expect(track.segments[1][0].time == Self.start.addingTimeInterval(5))
    }

    @Test func refusesFilesWithoutATrack() {
        let empty = GPX.header(creator: "TuneDash", name: "x", source: nil, time: Self.start) + GPX.footer
        #expect(throws: GPXReadError.noTrackPoints) { try GPX.read(Data(empty.utf8)) }
        #expect(throws: GPXReadError.self) { try GPX.read(Data("not xml".utf8)) }
    }
}

struct TrackTimelineTests {
    static let start = GPXTests.start

    /// 0.001° of latitude is about 111.2 m.
    static func point(_ seconds: Double, _ north: Double, rpm: Double? = nil, speed: Double? = nil) -> TrackPoint {
        var live: LiveData?
        if let rpm {
            live = LiveData()
            live?.rpm = rpm
            live?.voltage = 14
        }
        return TrackPoint(
            time: start.addingTimeInterval(seconds), latitude: 48 + north * 0.001, longitude: 11,
            speed: speed, ignition: live
        )
    }

    /// Two segments: a drive north with a stop, then, after a 60 s gap, on from where it stopped.
    static let timeline = TrackTimeline(GPXTrack(segments: [
        [point(0, 0, rpm: 900), point(10, 1, rpm: 3000), point(20, 1, rpm: 800), point(30, 2, rpm: 2000)],
        [point(90, 2), point(100, 3, rpm: 2500)],
    ]))!

    @Test func measuresTimeAndDistance() {
        let timeline = Self.timeline
        #expect(timeline.duration == 100)
        #expect(timeline.segmentCount == 2)
        #expect(abs(timeline.totalDistance - 333.6) < 0.5)
        #expect(timeline.distances[4] == timeline.distances[3])
        #expect(timeline.peakRPM == [900, 3000, 3000, 3000, 3000, 3000])
        #expect(timeline.hasIgnition)
    }

    @Test func interpolatesBetweenPoints() throws {
        let sample = Self.timeline.sample(atElapsed: 5)
        #expect(sample.index == 0)
        #expect(abs(sample.latitude - 48.0005) < 1e-9)
        #expect(abs(sample.distance - 55.6) < 0.1)
        #expect(sample.time == Self.start.addingTimeInterval(5))
        let live = try #require(sample.ignition)
        #expect(live.rpm == 1950)
        #expect(sample.peakRPM == 1950)
        // No recorded speed: worked out from the neighbours.
        #expect(abs(try #require(sample.speed) - 8.34) < 0.05)
        #expect(sample.course == 0)
    }

    @Test func interpolatesTheGForcesWithinASegmentOnly() throws {
        func g(_ lateral: Double, _ longitudinal: Double) -> GForce {
            GForce(lateral: lateral, longitudinal: longitudinal, lateralPeak: lateral * 2, longitudinalPeak: longitudinal * 2)
        }
        let points = [
            TrackPoint(time: Self.start, latitude: 1, longitude: 2, gForce: g(0.2, -0.1)),
            TrackPoint(time: Self.start + 1, latitude: 1, longitude: 2.0001, gForce: g(0.4, 0.1)),
            TrackPoint(time: Self.start + 2, latitude: 1, longitude: 2.0002),
            // After a gap.
            TrackPoint(time: Self.start + 30, latitude: 1, longitude: 2.0003, gForce: g(-0.3, 0)),
            TrackPoint(time: Self.start + 31, latitude: 1, longitude: 2.0004, gForce: g(-0.1, 0)),
        ]
        let track = GPXTrack(segments: [Array(points[0..<3]), Array(points[3...])])
        let timeline = try #require(TrackTimeline(track))
        #expect(timeline.hasGForce)

        let half = try #require(timeline.sample(atElapsed: 0.5).gForce)
        #expect(abs(half.lateral - 0.3) < 1e-9)
        #expect(abs(half.longitudinal) < 1e-9)
        #expect(abs(half.lateralPeak - 0.6) < 1e-9)
        // Toward a point without g-forces, the nearer point decides.
        #expect(timeline.gForce(atElapsed: 1.4) == g(0.4, 0.1))
        #expect(timeline.gForce(atElapsed: 1.6) == nil)
        // Nothing in the gap, then the next segment's.
        #expect(timeline.gForce(atElapsed: 10) == nil)
        #expect(timeline.gForce(atElapsed: 30) == g(-0.3, 0))
        #expect(abs((timeline.gForce(atElapsed: 30.5)?.lateral ?? 0) + 0.2) < 1e-9)

        let without = try #require(TrackTimeline(GPXTrack(segments: [[TrackPoint(time: Self.start, latitude: 1, longitude: 2)]])))
        #expect(!without.hasGForce)
    }

    @Test func holdsTheLastPointInAGap() {
        let sample = Self.timeline.sample(atElapsed: 60)
        #expect(sample.index == 3)
        #expect(sample.latitude == 48.002)
        // Nothing is known about the engine while the app wasn't recording.
        #expect(sample.ignition == nil)
        #expect(sample.speed == nil)
        #expect(sample.peakRPM == 3000)

        // A point without readings next to one with them: the nearer one decides.
        #expect(Self.timeline.sample(atElapsed: 94).ignition == nil)
        #expect(Self.timeline.sample(atElapsed: 96).ignition?.rpm == 2500)
    }

    @Test func playbackSkipsGaps() {
        #expect(Self.timeline.skippingGap(25) == 25)
        #expect(Self.timeline.skippingGap(30) == 30)
        #expect(Self.timeline.skippingGap(31) == 90)
        #expect(Self.timeline.skippingGap(95) == 95)
    }

    @Test func clampsToTheTrack() {
        #expect(Self.timeline.sample(atElapsed: -5).elapsed == 0)
        let end = Self.timeline.sample(atElapsed: 500)
        #expect(end.index == 5)
        #expect(end.ignition?.rpm == 2500)
    }

    @Test func findsTheTimeForADistance() {
        let timeline = Self.timeline
        #expect(timeline.elapsed(atDistance: 0) == 0)
        #expect(abs(timeline.elapsed(atDistance: timeline.distances[1] / 2) - 5) < 1e-6)
        // Reaching the stop's distance means arriving there, not leaving.
        #expect(timeline.elapsed(atDistance: timeline.distances[1]) == 10)
        // The end of the first segment is the same distance as the start of the second.
        #expect(timeline.elapsed(atDistance: timeline.distances[3]) == 30)
        #expect(timeline.elapsed(atDistance: timeline.totalDistance) == 100)
        #expect(timeline.elapsed(atDistance: 10_000) == 100)
    }

    @Test func turnsTheShortWayRound() throws {
        let east = TrackPoint(time: Self.start, latitude: 0, longitude: 0, course: 350)
        let west = TrackPoint(time: Self.start.addingTimeInterval(2), latitude: 0, longitude: 0, course: 10)
        let timeline = try #require(TrackTimeline(GPXTrack(segments: [[east, west]])))
        #expect(abs(try #require(timeline.sample(atElapsed: 1).course) - 0) < 1e-9)
        #expect(abs(try #require(timeline.sample(atElapsed: 0.5).course) - 355) < 1e-9)
    }

    /// Driving a quarter circle to the right in 10 s, then straight on, then crawling.
    @Test func measuresTheTurnRate() throws {
        let start = Self.start
        var points: [TrackPoint] = []
        for second in 0...20 {
            let course = second <= 10 ? Double(second) * 9 : 90
            points.append(TrackPoint(time: start.addingTimeInterval(Double(second)), latitude: 0, longitude: 0, speed: 10, course: course))
        }
        points.append(TrackPoint(time: start.addingTimeInterval(21), latitude: 0, longitude: 0, speed: 0.5, course: 200))
        let timeline = try #require(TrackTimeline(GPXTrack(segments: [points])))

        #expect(abs(try #require(timeline.turnRate(atElapsed: 5)) - 9) < 1e-9)
        #expect(abs(try #require(timeline.turnRate(atElapsed: 15))) < 1e-9)
        // Too slow for the course to mean anything.
        #expect(timeline.turnRate(atElapsed: 21) == nil)

        // Left is negative, also across north.
        let left = [350.0, 0, 10].reversed().enumerated().map { second, course in
            TrackPoint(time: start.addingTimeInterval(Double(second)), latitude: 0, longitude: 0, speed: 10, course: course)
        }
        let turningLeft = try #require(TrackTimeline(GPXTrack(segments: [left])))
        #expect(abs(try #require(turningLeft.turnRate(atElapsed: 1)) + 10) < 1e-9)
    }

    @Test func noTurnRateAcrossAGap() {
        #expect(Self.timeline.turnRate(atElapsed: 30, window: 4) == nil)
    }

    @Test func emptyTrackHasNoTimeline() {
        #expect(TrackTimeline(GPXTrack(segments: [[]])) == nil)
    }

    static func sample(_ seconds: Double, rpm: Double) -> IgnitionSample {
        var live = LiveData()
        live.rpm = rpm
        live.voltage = 14
        return IgnitionSample(time: start.addingTimeInterval(seconds), ignition: live)
    }

    /// Recorded in a garage: the gauges play, the position is unknown.
    @Test func playsReadingsWithoutPosition() throws {
        let timeline = try #require(TrackTimeline(GPXTrack(
            segments: [],
            samples: [Self.sample(0, rpm: 900), Self.sample(1, rpm: 3000), Self.sample(2, rpm: 1000)]
        )))
        #expect(!timeline.hasPosition)
        #expect(timeline.hasIgnition)
        #expect(timeline.duration == 2)
        #expect(timeline.totalDistance == 0)
        #expect(timeline.segmentCount == 0)
        #expect(timeline.samplesWithoutFix == 3)
        #expect(timeline.startTime == Self.start)

        let sample = timeline.sample(atElapsed: 0.5)
        #expect(!sample.hasFix)
        #expect(sample.ignition?.rpm == 1950)
        #expect(sample.peakRPM == 1950)
        #expect(sample.speed == nil)
        #expect(sample.time == Self.start.addingTimeInterval(0.5))
        #expect(timeline.sample(atElapsed: 2).peakRPM == 3000)
        #expect(timeline.skippingGap(1.5) == 1.5)
        #expect(timeline.elapsed(atDistance: 100) == 0)
        #expect(timeline.turnRate(atElapsed: 1) == nil)
    }

    /// GPS lost in a tunnel from 20 s to 40 s, readings every 5 s in between;
    /// then a gap without anything from 50 s to 120 s.
    static let tunnel = TrackTimeline(GPXTrack(
        segments: [
            [point(0, 0, rpm: 900), point(10, 1, rpm: 2000), point(20, 2, rpm: 2000)],
            [point(40, 2, rpm: 3000), point(50, 3, rpm: 3000)],
            [point(120, 3, rpm: 1000), point(130, 4, rpm: 1000)],
        ],
        samples: [sample(25, rpm: 4000), sample(30, rpm: 5000), sample(35, rpm: 4000)]
    ))!

    @Test func playsReadingsThroughATunnel() throws {
        let timeline = Self.tunnel
        #expect(timeline.duration == 130)
        #expect(timeline.points.count == 7)
        #expect(timeline.peakRPM == [900, 2000, 2000, 5000, 5000, 5000, 5000])

        // In the tunnel: the position holds at its entrance, the gauges move on.
        let inside = timeline.sample(atElapsed: 27.5)
        #expect(!inside.hasFix)
        #expect(inside.index == 2)
        #expect(inside.latitude == 48.002)
        #expect(inside.speed == nil)
        #expect(inside.ignition?.rpm == 4500)
        #expect(inside.peakRPM == 4500)
        // Between the last fix and the first reading in the tunnel.
        #expect(timeline.sample(atElapsed: 22.5).ignition?.rpm == 3000)
        // Out of the tunnel, on the track again.
        let out = timeline.sample(atElapsed: 45)
        #expect(out.hasFix)
        #expect(out.ignition?.rpm == 3000)
        #expect(timeline.sample(atElapsed: 5).hasFix)

        // Playback runs through the tunnel but skips the stretch without anything.
        #expect(timeline.skippingGap(22) == 22)
        #expect(timeline.skippingGap(37) == 37)
        #expect(timeline.skippingGap(60) == 120)
        #expect(timeline.sample(atElapsed: 60).ignition == nil)
        #expect(timeline.turnRate(atElapsed: 30) == nil)

        // Every moment recorded, in order, and where the stretches break.
        #expect(timeline.recordedElapsed == [0, 10, 20, 25, 30, 35, 40, 50, 120, 130])
        #expect(timeline.recordedElapsed.indices.map(timeline.continuesRecording(at:))
            == [false, true, true, true, true, true, true, true, false, true])
    }

    /// No fix yet when the recording starts: the readings come first, and the
    /// marker waits at the first point.
    @Test func readingsBeforeTheFirstFix() throws {
        let timeline = try #require(TrackTimeline(GPXTrack(
            segments: [[Self.point(10, 0, rpm: 2000), Self.point(20, 1, rpm: 2000)]],
            samples: [Self.sample(0, rpm: 800), Self.sample(5, rpm: 1000)]
        )))
        #expect(timeline.startTime == Self.start)
        #expect(timeline.elapsed == [10, 20])
        #expect(timeline.duration == 20)
        let early = timeline.sample(atElapsed: 2.5)
        #expect(!early.hasFix)
        #expect(early.latitude == 48)
        #expect(early.distance == 0)
        #expect(early.ignition?.rpm == 900)
        #expect(timeline.sample(atElapsed: 15).hasFix)
        #expect(timeline.elapsed(atDistance: 0) == 0)
        #expect(abs(timeline.elapsed(atDistance: timeline.totalDistance / 2) - 15) < 1e-6)
    }
}
