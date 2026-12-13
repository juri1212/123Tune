import Foundation
import TuneProtocol

/// A track laid out for playback: every point with its time and distance from
/// the start, so a slider over either can find the position and the readings
/// in between two points.
///
/// The ignition's readings recorded without a GPS fix (`GPXTrack.samples`)
/// play on the same clock: the gauges move on while the position holds. A
/// recording made entirely without a fix has readings but no points.
///
/// Time runs on through the gaps between segments, as on the clock. Distance
/// doesn't count the jump across a gap, like the recorder's own total.
public struct TrackTimeline: Sendable {
    public struct Sample: Equatable, Sendable {
        /// The last point at or before this moment, or the first point before
        /// the track starts; 0 when the drive has no points.
        public var index: Int
        public var time: Date
        /// Seconds since the drive's start.
        public var elapsed: TimeInterval
        /// Meters from the start along the track.
        public var distance: Double
        /// True on the track; false where GPS had no fix, where the position
        /// is the last one known (or the first, before the track starts).
        public var hasFix: Bool
        /// Both 0 when the drive has no points (see `hasPosition`).
        public var latitude: Double
        public var longitude: Double
        public var elevation: Double?
        /// m/s: the recorded GPS speed, or worked out from the positions when the file has none.
        public var speed: Double?
        /// Degrees clockwise from true north.
        public var course: Double?
        /// The ignition's readings, nil where none were recorded.
        public var ignition: LiveData?
        /// The highest rpm from the start up to here.
        public var peakRPM: Double
        /// The car's g-forces, nil where none were recorded and off the track.
        public var gForce: GForce?
    }

    /// The points with a position. Empty for a drive recorded without a fix.
    public let points: [TrackPoint]
    /// Seconds from the drive's start to each point.
    public let elapsed: [TimeInterval]
    /// Meters from the first point to each point, not counting gaps between segments.
    public let distances: [Double]
    /// Segment number of each point.
    public let segmentIndex: [Int]
    /// Highest rpm up to and including each point.
    public let peakRPM: [Double]
    /// Recorded speed, or one from the neighbouring positions.
    private let speeds: [Double?]
    private let courses: [Double?]

    /// Every moment with readings or a position, points and samples, in time order.
    private let entries: [Entry]
    /// Seconds from the start to each entry.
    private let entryElapsed: [TimeInterval]
    /// Highest rpm up to and including each entry.
    private let entryPeak: [Double]

    private struct Entry: Sendable {
        var ignition: LiveData?
        /// Index into `points`, nil for a reading without a fix.
        var point: Int?
    }

    /// The first point or reading.
    public let startTime: Date
    /// Seconds from the first to the last point or reading.
    public var duration: TimeInterval { entryElapsed[entryElapsed.count - 1] }
    public var totalDistance: Double { distances.last ?? 0 }
    public var segmentCount: Int { segmentIndex.last.map { $0 + 1 } ?? 0 }
    /// True if at least one point or reading has the ignition's readings.
    public let hasIgnition: Bool
    /// True if at least one point has the car's g-forces.
    public let hasGForce: Bool
    /// False for a drive recorded entirely without a GPS fix.
    public var hasPosition: Bool { !points.isEmpty }
    /// Readings recorded without a fix.
    public let samplesWithoutFix: Int
    /// Seconds from the start to every moment recorded, points and readings
    /// without a fix, in time order.
    public var recordedElapsed: [TimeInterval] { entryElapsed }

    /// Whether moments `i - 1` and `i` of `recordedElapsed` are one stretch of
    /// recording rather than either side of a gap.
    public func continuesRecording(at i: Int) -> Bool {
        i > 0 && i < entries.count && connected(i - 1, i)
    }

    /// Readings without a fix further apart than this, from each other or
    /// from a point, leave a gap in between, as between segments.
    public static let maxSampleGap: TimeInterval = 10

    /// Nil for a track without points or readings.
    public init?(_ track: GPXTrack) {
        let segments = track.segments.filter { !$0.isEmpty }
        let samples = track.samples
        let firstTimes = [segments.first?.first?.time, samples.first?.time].compactMap { $0 }
        guard let start = firstTimes.min() else { return nil }
        startTime = start

        var points: [TrackPoint] = []
        var elapsed: [TimeInterval] = []
        var distances: [Double] = []
        var segmentIndex: [Int] = []
        var distance = 0.0
        for (number, segment) in segments.enumerated() {
            for (offset, point) in segment.enumerated() {
                if offset > 0 { distance += Self.meters(from: segment[offset - 1], to: point) }
                points.append(point)
                elapsed.append(point.time.timeIntervalSince(start))
                distances.append(distance)
                segmentIndex.append(number)
            }
        }

        // Points and samples merged by time; at the same moment the point comes first.
        var entries: [Entry] = []
        var entryElapsed: [TimeInterval] = []
        var entryPeak: [Double] = []
        var peaks: [Double] = []
        var peak = 0.0
        var p = 0, s = 0
        while p < points.count || s < samples.count {
            let takePoint = s == samples.count || (p < points.count && points[p].time <= samples[s].time)
            let entry: Entry
            let time: Date
            if takePoint {
                entry = Entry(ignition: points[p].ignition, point: p)
                time = points[p].time
            } else {
                entry = Entry(ignition: samples[s].ignition, point: nil)
                time = samples[s].time
            }
            peak = max(peak, entry.ignition?.rpm ?? 0)
            entries.append(entry)
            entryElapsed.append(time.timeIntervalSince(start))
            entryPeak.append(peak)
            if takePoint {
                peaks.append(peak)
                p += 1
            } else {
                s += 1
            }
        }

        self.points = points
        self.elapsed = elapsed
        self.distances = distances
        self.segmentIndex = segmentIndex
        self.peakRPM = peaks
        self.entries = entries
        self.entryElapsed = entryElapsed
        self.entryPeak = entryPeak
        self.hasIgnition = entries.contains { $0.ignition != nil }
        self.hasGForce = points.contains { $0.gForce != nil }
        self.samplesWithoutFix = samples.count

        // Fill in speed and course from the neighbours in the same segment.
        var speeds: [Double?] = []
        var courses: [Double?] = []
        speeds.reserveCapacity(points.count)
        courses.reserveCapacity(points.count)
        for i in points.indices {
            let before = i > 0 && segmentIndex[i - 1] == segmentIndex[i] ? i - 1 : i
            let after = i + 1 < points.count && segmentIndex[i + 1] == segmentIndex[i] ? i + 1 : i
            let meters = distances[after] - distances[before]
            let seconds = elapsed[after] - elapsed[before]
            speeds.append(points[i].speed ?? (seconds > 0 ? meters / seconds : nil))
            courses.append(points[i].course ?? (meters > 1 ? Self.bearing(from: points[before], to: points[after]) : nil))
        }
        self.speeds = speeds
        self.courses = courses
    }

    /// The position and readings `seconds` after the start, between the two
    /// points or readings around it. Where there's no fix, the last position
    /// holds; in a gap without readings either, the readings are nil.
    public func sample(atElapsed seconds: TimeInterval) -> Sample {
        let t = min(max(seconds, 0), duration)
        var sample = position(at: t)
        let (ignition, peak) = readings(at: t)
        sample.ignition = ignition
        sample.peakRPM = peak
        sample.gForce = gForce(atElapsed: t)
        return sample
    }

    /// The car's g-forces `seconds` after the start, between the two points
    /// around it. Nil before and after the track, in a gap between segments
    /// and where none were recorded.
    public func gForce(atElapsed seconds: TimeInterval) -> GForce? {
        guard !points.isEmpty else { return nil }
        let i = lastIndex(in: elapsed, atMost: seconds)
        guard seconds >= elapsed[i] else { return nil }
        if seconds == elapsed[i] { return points[i].gForce }
        let j = i + 1
        guard j < points.count, segmentIndex[j] == segmentIndex[i], elapsed[j] > elapsed[i] else { return nil }
        return Self.mix(points[i].gForce, points[j].gForce, (seconds - elapsed[i]) / (elapsed[j] - elapsed[i]))
    }

    /// Seconds after the start when the track first reaches `meters` from its start.
    public func elapsed(atDistance meters: Double) -> TimeInterval {
        guard !points.isEmpty else { return 0 }
        guard meters > 0 else { return 0 }
        guard meters < totalDistance else {
            // The first point at the full distance, not a wait at the end.
            return elapsed[firstIndex(in: distances, atLeast: totalDistance)]
        }
        let j = firstIndex(in: distances, atLeast: meters)
        let i = j - 1
        guard i >= 0, segmentIndex[i] == segmentIndex[j], distances[j] > distances[i] else { return elapsed[j] }
        let f = (meters - distances[i]) / (distances[j] - distances[i])
        return Self.mix(elapsed[i], elapsed[j], f)
    }

    /// Playback skips the gaps where nothing was recorded: inside one, the end
    /// of the gap; anywhere else, `seconds` itself. Stretches with readings but
    /// no fix aren't gaps.
    public func skippingGap(_ seconds: TimeInterval) -> TimeInterval {
        let i = lastIndex(in: entryElapsed, atMost: seconds)
        guard i + 1 < entries.count, !connected(i, i + 1), seconds > entryElapsed[i] else { return seconds }
        return entryElapsed[i + 1]
    }

    /// How fast the car was turning at `seconds`, in degrees per second, positive to the
    /// right: the change of course from `window / 2` before to `window / 2` after. Nil
    /// when the course isn't known on both sides, below `minimumSpeed` (m/s), where GPS
    /// courses wander, or across a gap between segments or without a fix.
    public func turnRate(atElapsed seconds: TimeInterval, window: TimeInterval = 2, minimumSpeed: Double = 2) -> Double? {
        let before = sample(atElapsed: seconds - window / 2)
        let after = sample(atElapsed: seconds + window / 2)
        let interval = after.elapsed - before.elapsed
        guard interval >= window / 4, before.hasFix, after.hasFix,
              segmentIndex[before.index] == segmentIndex[after.index],
              let from = before.course, let to = after.course,
              let v1 = before.speed, let v2 = after.speed, min(v1, v2) >= minimumSpeed
        else { return nil }
        var delta = (to - from).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta / interval
    }

    // MARK: - Position and readings

    /// Where the car was at `t`, without the readings.
    private func position(at t: TimeInterval) -> Sample {
        guard !points.isEmpty else {
            return Sample(
                index: 0, time: startTime.addingTimeInterval(t), elapsed: t, distance: 0, hasFix: false,
                latitude: 0, longitude: 0, elevation: nil, speed: nil, course: nil, ignition: nil, peakRPM: 0
            )
        }
        // Last point at or before t, or the first one before the track starts.
        let i = lastIndex(in: elapsed, atMost: t)
        let j = i + 1
        guard t >= elapsed[i], j < points.count, segmentIndex[j] == segmentIndex[i], elapsed[j] > elapsed[i] else {
            return position(at: i, elapsed: t)
        }
        let f = (t - elapsed[i]) / (elapsed[j] - elapsed[i])
        let a = points[i], b = points[j]
        return Sample(
            index: i,
            time: startTime.addingTimeInterval(t),
            elapsed: t,
            distance: Self.mix(distances[i], distances[j], f),
            hasFix: true,
            latitude: Self.mix(a.latitude, b.latitude, f),
            longitude: Self.mix(a.longitude, b.longitude, f),
            elevation: Self.mix(a.elevation, b.elevation, f),
            speed: Self.mix(speeds[i], speeds[j], f),
            course: Self.mixAngle(courses[i], courses[j], f),
            ignition: nil,
            peakRPM: 0
        )
    }

    /// At point `i`, or holding it outside the track or in a gap.
    private func position(at i: Int, elapsed t: TimeInterval) -> Sample {
        let point = points[i]
        let onPoint = t == elapsed[i]
        return Sample(
            index: i,
            time: startTime.addingTimeInterval(t),
            elapsed: t,
            distance: t < elapsed[i] ? 0 : distances[i],
            hasFix: onPoint,
            latitude: point.latitude,
            longitude: point.longitude,
            elevation: point.elevation,
            speed: onPoint ? speeds[i] : nil,
            course: courses[i],
            ignition: nil,
            peakRPM: 0
        )
    }

    /// The ignition's readings at `t`, and the highest rpm up to then.
    private func readings(at t: TimeInterval) -> (LiveData?, Double) {
        let i = lastIndex(in: entryElapsed, atMost: t)
        let j = i + 1
        guard j < entries.count, connected(i, j), entryElapsed[j] > entryElapsed[i] else {
            let ignition = t == entryElapsed[i] ? entries[i].ignition : nil
            return (ignition, entryPeak[i])
        }
        let f = (t - entryElapsed[i]) / (entryElapsed[j] - entryElapsed[i])
        let ignition = Self.mix(entries[i].ignition, entries[j].ignition, f)
        return (ignition, max(entryPeak[i], ignition?.rpm ?? 0))
    }

    /// Whether entries `i` and `j` are one stretch of recording rather than a
    /// gap: points of the same segment, or a reading without a fix close
    /// enough to its neighbour.
    private func connected(_ i: Int, _ j: Int) -> Bool {
        if let a = entries[i].point, let b = entries[j].point {
            return segmentIndex[a] == segmentIndex[b]
        }
        return entryElapsed[j] - entryElapsed[i] <= Self.maxSampleGap
    }

    // MARK: - Search

    /// The last index whose value is at most `value`; 0 if none is.
    private func lastIndex(in values: [Double], atMost value: Double) -> Int {
        var low = 0, high = values.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if values[mid] <= value { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// The first index whose value is at least `value`; the last index if none is.
    private func firstIndex(in values: [Double], atLeast value: Double) -> Int {
        var low = 0, high = values.count - 1
        while low < high {
            let mid = (low + high) / 2
            if values[mid] >= value { high = mid } else { low = mid + 1 }
        }
        return low
    }

    // MARK: - Geometry

    /// Mean Earth radius in meters.
    private static let earthRadius = 6_371_008.8

    /// Great-circle distance in meters.
    public static func meters(from a: TrackPoint, to b: TrackPoint) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// Initial bearing in degrees clockwise from true north.
    static func bearing(from a: TrackPoint, to b: TrackPoint) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let degrees = atan2(y, x) * 180 / .pi
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    // MARK: - Interpolation

    private static func mix(_ a: Double, _ b: Double, _ f: Double) -> Double {
        a + (b - a) * f
    }

    /// Both values mixed; with only one, the one from the nearer point.
    private static func mix(_ a: Double?, _ b: Double?, _ f: Double) -> Double? {
        switch (a, b) {
        case let (a?, b?): mix(a, b, f)
        default: f < 0.5 ? a : b
        }
    }

    /// The shorter way round, so 350° to 10° passes north.
    private static func mixAngle(_ a: Double?, _ b: Double?, _ f: Double) -> Double? {
        guard let a, let b else { return f < 0.5 ? a : b }
        var delta = (b - a).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return (a + delta * f + 360).truncatingRemainder(dividingBy: 360)
    }

    /// G-forces mixed, peaks included. If only one point has them, the nearer
    /// point decides.
    private static func mix(_ a: GForce?, _ b: GForce?, _ f: Double) -> GForce? {
        guard let a, let b else { return f < 0.5 ? a : b }
        return GForce(
            lateral: mix(a.lateral, b.lateral, f),
            longitudinal: mix(a.longitudinal, b.longitudinal, f),
            lateralPeak: mix(a.lateralPeak, b.lateralPeak, f),
            longitudinalPeak: mix(a.longitudinalPeak, b.longitudinalPeak, f)
        )
    }

    /// Readings mixed channel by channel. If only one point has readings, the
    /// nearer point decides, so a stretch without data stays without.
    private static func mix(_ a: LiveData?, _ b: LiveData?, _ f: Double) -> LiveData? {
        guard let a, let b else { return f < 0.5 ? a : b }
        var live = LiveData()
        live.rpm = mix(a.rpm, b.rpm, f)
        live.advance = mix(a.advance, b.advance, f)
        live.manifoldPressure = mix(a.manifoldPressure, b.manifoldPressure, f)
        live.temperature = mix(a.temperature, b.temperature, f)
        live.voltage = mix(a.voltage, b.voltage, f)
        live.coilCurrent = mix(a.coilCurrent, b.coilCurrent, f)
        live.tuningMode = f < 0.5 ? a.tuningMode : b.tuningMode
        return live
    }
}
