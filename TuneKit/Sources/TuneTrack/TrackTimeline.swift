import Foundation
import TuneProtocol

/// A track laid out for playback: every point with its time and distance from
/// the start, so a slider over either can find the position and the readings
/// in between two points.
///
/// Time runs on through the gaps between segments, as on the clock. Distance
/// doesn't count the jump across a gap, like the recorder's own total.
public struct TrackTimeline: Sendable {
    public struct Sample: Equatable, Sendable {
        /// The last point at or before this moment.
        public var index: Int
        public var time: Date
        /// Seconds since the first point.
        public var elapsed: TimeInterval
        /// Meters from the start along the track.
        public var distance: Double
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
    }

    public let points: [TrackPoint]
    /// Seconds from the first point to each point.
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

    public var startTime: Date { points[0].time }
    public var duration: TimeInterval { elapsed[elapsed.count - 1] }
    public var totalDistance: Double { distances[distances.count - 1] }
    public var segmentCount: Int { segmentIndex[segmentIndex.count - 1] + 1 }
    /// True if at least one point has the ignition's readings.
    public let hasIgnition: Bool

    /// Nil for a track without points.
    public init?(_ track: GPXTrack) {
        let segments = track.segments.filter { !$0.isEmpty }
        guard let first = segments.first?.first else { return nil }

        var points: [TrackPoint] = []
        var elapsed: [TimeInterval] = []
        var distances: [Double] = []
        var segmentIndex: [Int] = []
        var peaks: [Double] = []
        var distance = 0.0
        var peak = 0.0
        for (number, segment) in segments.enumerated() {
            for (offset, point) in segment.enumerated() {
                if offset > 0 { distance += Self.meters(from: segment[offset - 1], to: point) }
                peak = max(peak, point.ignition?.rpm ?? 0)
                points.append(point)
                elapsed.append(point.time.timeIntervalSince(first.time))
                distances.append(distance)
                segmentIndex.append(number)
                peaks.append(peak)
            }
        }

        self.points = points
        self.elapsed = elapsed
        self.distances = distances
        self.segmentIndex = segmentIndex
        self.peakRPM = peaks
        self.hasIgnition = points.contains { $0.ignition != nil }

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

    /// The position and readings `seconds` after the first point, between the
    /// two points around it. In a gap between segments, the last point before
    /// the gap holds.
    public func sample(atElapsed seconds: TimeInterval) -> Sample {
        let t = min(max(seconds, 0), duration)
        // Last point at or before t.
        let i = lastIndex(in: elapsed, atMost: t)
        let j = i + 1
        guard j < points.count, segmentIndex[j] == segmentIndex[i], elapsed[j] > elapsed[i] else {
            return sample(at: i, elapsed: t)
        }
        let f = (t - elapsed[i]) / (elapsed[j] - elapsed[i])
        let a = points[i], b = points[j]
        let ignition = Self.mix(a.ignition, b.ignition, f)
        return Sample(
            index: i,
            time: a.time.addingTimeInterval(t - elapsed[i]),
            elapsed: t,
            distance: Self.mix(distances[i], distances[j], f),
            latitude: Self.mix(a.latitude, b.latitude, f),
            longitude: Self.mix(a.longitude, b.longitude, f),
            elevation: Self.mix(a.elevation, b.elevation, f),
            speed: Self.mix(speeds[i], speeds[j], f),
            course: Self.mixAngle(courses[i], courses[j], f),
            ignition: ignition,
            peakRPM: max(peakRPM[i], ignition?.rpm ?? 0)
        )
    }

    /// Seconds after the first point when the track first reaches `meters` from the start.
    public func elapsed(atDistance meters: Double) -> TimeInterval {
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

    /// Playback skips the gaps between segments: inside one, the start of the next
    /// segment; anywhere else, `seconds` itself.
    public func skippingGap(_ seconds: TimeInterval) -> TimeInterval {
        let i = lastIndex(in: elapsed, atMost: seconds)
        guard i + 1 < points.count, segmentIndex[i + 1] != segmentIndex[i], seconds > elapsed[i] else { return seconds }
        return elapsed[i + 1]
    }

    /// How fast the car was turning at `seconds`, in degrees per second, positive to the
    /// right: the change of course from `window / 2` before to `window / 2` after. Nil
    /// when the course isn't known on both sides, below `minimumSpeed` (m/s), where GPS
    /// courses wander, or across a gap between segments.
    public func turnRate(atElapsed seconds: TimeInterval, window: TimeInterval = 2, minimumSpeed: Double = 2) -> Double? {
        let before = sample(atElapsed: seconds - window / 2)
        let after = sample(atElapsed: seconds + window / 2)
        let interval = after.elapsed - before.elapsed
        guard interval >= window / 4,
              segmentIndex[before.index] == segmentIndex[after.index],
              let from = before.course, let to = after.course,
              let v1 = before.speed, let v2 = after.speed, min(v1, v2) >= minimumSpeed
        else { return nil }
        var delta = (to - from).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta / interval
    }

    private func sample(at i: Int, elapsed t: TimeInterval) -> Sample {
        let point = points[i]
        return Sample(
            index: i,
            time: point.time.addingTimeInterval(t - elapsed[i]),
            elapsed: t,
            distance: distances[i],
            latitude: point.latitude,
            longitude: point.longitude,
            elevation: point.elevation,
            speed: t > elapsed[i] && i + 1 < points.count ? nil : speeds[i],
            course: courses[i],
            ignition: t > elapsed[i] && i + 1 < points.count ? nil : point.ignition,
            peakRPM: peakRPM[i]
        )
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
