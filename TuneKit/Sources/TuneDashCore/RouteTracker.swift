import CoreLocation
import Foundation
import MapKit

/// One instruction of a route and the road leading up to it. The instruction
/// is what to do at the end of the step: "Turn left onto Frankenstraße" with
/// 1648 m means drive 1648 m, then turn left. MapKit's first step is usually
/// empty and has no length; its last one ends at the destination ("The
/// destination is on your right").
public struct RouteStep: Sendable {
    public let instructions: String
    public let points: [MKMapPoint]

    public init(instructions: String, points: [MKMapPoint]) {
        self.instructions = instructions
        self.points = points
    }
}

extension RouteStep {
    public init(_ step: MKRoute.Step) {
        let polyline = step.polyline
        self.init(
            instructions: step.instructions,
            points: Array(UnsafeBufferPointer(start: polyline.points(), count: polyline.pointCount))
        )
    }
}

/// What the driver does at a maneuver, for the turn arrow. MapKit gives only
/// the instruction text, so the direction comes from the road geometry.
public enum Maneuver: Equatable, Sendable {
    /// Degrees from straight on: negative is left, positive right. Nil when
    /// the route starts or ends right at the maneuver, so there's no road to
    /// measure.
    case turn(Double?)
    /// Enter a roundabout and leave it in this direction (degrees, as for `turn`).
    case roundabout(Double?)
    case arrive
}

/// Follows a position along a route: which step it's on, how far it is to the
/// next maneuver, and how far it is from the route line.
public struct RouteTracker: Sendable {
    public struct Position: Equatable, Sendable {
        /// The step being driven. Its instruction is the next maneuver, at its end.
        public var step: Int
        /// Meters along the route from its start.
        public var traveled: CLLocationDistance
        /// Meters to the end of `step`.
        public var toStepEnd: CLLocationDistance
        /// Meters to the end of the route.
        public var remaining: CLLocationDistance
        /// Meters between the position and the route line.
        public var offset: CLLocationDistance
    }

    /// The instruction to show next.
    public struct Upcoming: Equatable, Sendable {
        public var step: Int
        public var maneuver: Maneuver
        public var instructions: String
        /// Meters to the maneuver.
        public var distance: CLLocationDistance
    }

    public let steps: [RouteStep]
    /// The maneuver at the end of each step.
    public let maneuvers: [Maneuver]
    /// Meters from start to end.
    public let length: CLLocationDistance

    private let segments: [Segment]
    private let stepStarts: [CLLocationDistance]
    private let stepEnds: [CLLocationDistance]
    private var traveled: CLLocationDistance = 0

    /// How far back and ahead of the last position to look for the next one.
    /// The window keeps a road that the route uses twice, or passes again
    /// later, from pulling the position forward or back.
    public static let lookBehind: CLLocationDistance = 150
    public static let lookAhead: CLLocationDistance = 2_000

    public init(steps: [RouteStep]) {
        self.steps = steps
        var segments: [Segment] = []
        var starts: [CLLocationDistance] = []
        var ends: [CLLocationDistance] = []
        var total: CLLocationDistance = 0
        for (index, step) in steps.enumerated() {
            starts.append(total)
            for (a, b) in zip(step.points, step.points.dropFirst()) {
                let length = a.distance(to: b)
                segments.append(Segment(a: a, b: b, step: index, start: total, length: length))
                total += length
            }
            ends.append(total)
        }
        self.segments = segments
        self.stepStarts = starts
        self.stepEnds = ends
        self.length = total
        self.maneuvers = steps.indices.map { Self.maneuver(at: $0, steps: steps, segments: segments, starts: starts, ends: ends) }
    }

    public init(route: MKRoute) {
        self.init(steps: route.steps.map(RouteStep.init))
    }

    /// Finds `point` on the route near the last position. The tracker moves
    /// there only if the point is within `tolerance` meters of the line, so a
    /// detour doesn't drag it along the route.
    public mutating func locate(_ point: MKMapPoint, tolerance: CLLocationDistance) -> Position? {
        let from = traveled - Self.lookBehind
        let to = traveled + Self.lookAhead
        var candidates: [(segment: Int, along: CLLocationDistance, offset: CLLocationDistance)] = []
        for (index, segment) in segments.enumerated() {
            if segment.start + segment.length < from { continue }
            if segment.start > to { break }
            let (along, offset) = segment.project(point)
            candidates.append((index, along, offset))
        }
        guard let nearest = candidates.map(\.offset).min() else { return nil }
        // Among near ties, take the earliest: where the route comes back along
        // the same road, the car is on the first pass.
        guard let match = candidates.first(where: { $0.offset <= nearest + 5 }) else { return nil }
        let segment = segments[match.segment]
        let along = segment.start + match.along
        if match.offset <= tolerance { traveled = along }
        return Position(
            step: segment.step,
            traveled: along,
            toStepEnd: stepEnds[segment.step] - along,
            remaining: length - along,
            offset: match.offset
        )
    }

    /// The next instruction for `position`: the maneuver at the end of its step.
    public func upcoming(after position: Position) -> Upcoming {
        Upcoming(
            step: position.step,
            maneuver: maneuvers[position.step],
            instructions: steps[position.step].instructions,
            distance: position.toStepEnd
        )
    }

    // MARK: Turn geometry

    /// Road length before and after a maneuver that sets the turn direction.
    private static let approach: CLLocationDistance = 30
    /// After a roundabout entry, measure this far to get past the circle.
    private static let roundaboutReach: CLLocationDistance = 150
    /// Measure at least this far, even past the neighbouring maneuver.
    private static let minimumReach: CLLocationDistance = 10

    /// Lowercased words for "roundabout" in the languages MapKit's
    /// instructions come in most often around here.
    private static let roundaboutWords = [
        "roundabout", "kreisverkehr", "kreisel", "rond-point", "rotonda", "rotatoria",
        "rotonde", "glorieta", "rotunda", "rondell", "rundkørsel", "rundkjøring", "rondo",
    ]

    private static func maneuver(
        at index: Int,
        steps: [RouteStep],
        segments: [Segment],
        starts: [CLLocationDistance],
        ends: [CLLocationDistance]
    ) -> Maneuver {
        if index == steps.count - 1 { return .arrive }
        let text = steps[index].instructions.lowercased()
        let isRoundabout = roundaboutWords.contains { text.contains($0) }
        // The maneuver is where this step ends and the next one starts. Measure
        // the road on either side, but stop short of the neighbouring maneuvers.
        let angle: Double? = {
            guard !segments.isEmpty else { return nil }
            let at = ends[index]
            let before = max(at - approach, min(starts[index], at - minimumReach), 0)
            let reach = isRoundabout ? roundaboutReach : approach
            let after = min(at + reach, max(ends[index + 1], at + minimumReach), ends[ends.count - 1])
            guard at - before >= 1, after - at >= 1 else { return nil }
            let pivot = point(at: at, in: segments)
            let incoming = bearing(from: point(at: before, in: segments), to: pivot)
            let outgoing = bearing(from: pivot, to: point(at: after, in: segments))
            return remainder(outgoing - incoming, 360)
        }()
        return isRoundabout ? .roundabout(angle) : .turn(angle)
    }

    /// The point `distance` meters along the route.
    private static func point(at distance: CLLocationDistance, in segments: [Segment]) -> MKMapPoint {
        // The last segment that starts at or before `distance`.
        var low = 0
        var high = segments.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if segments[mid].start <= distance { low = mid } else { high = mid - 1 }
        }
        let segment = segments[low]
        let t = segment.length > 0 ? min(max((distance - segment.start) / segment.length, 0), 1) : 0
        return MKMapPoint(x: segment.a.x + t * (segment.b.x - segment.a.x), y: segment.a.y + t * (segment.b.y - segment.a.y))
    }

    /// Compass bearing in degrees. The map projection keeps angles, and map
    /// points grow southward.
    private static func bearing(from a: MKMapPoint, to b: MKMapPoint) -> Double {
        atan2(b.x - a.x, a.y - b.y) * 180 / .pi
    }

    private struct Segment: Sendable {
        let a: MKMapPoint
        let b: MKMapPoint
        let step: Int
        /// Meters along the route where this segment starts.
        let start: CLLocationDistance
        let length: CLLocationDistance

        /// Meters along the segment to the point nearest `p`, and the distance to it.
        func project(_ p: MKMapPoint) -> (along: CLLocationDistance, offset: CLLocationDistance) {
            let dx = b.x - a.x
            let dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared, 0), 1) : 0
            let nearest = MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)
            return (t * length, nearest.distance(to: p))
        }
    }
}
