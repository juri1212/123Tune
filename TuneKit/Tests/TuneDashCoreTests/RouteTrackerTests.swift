import CoreLocation
import Foundation
import MapKit
import Testing
import TuneDashCore

@Suite struct RouteTrackerTests {
    /// A point `east` and `north` meters from a spot near Stuttgart.
    private static func point(_ east: Double, _ north: Double) -> MKMapPoint {
        let origin = CLLocationCoordinate2D(latitude: 48.8, longitude: 9.2)
        let metersPerDegree = 111_320.0
        return MKMapPoint(CLLocationCoordinate2D(
            latitude: origin.latitude + north / metersPerDegree,
            longitude: origin.longitude + east / (metersPerDegree * cos(origin.latitude * .pi / 180))
        ))
    }

    private static func step(_ instructions: String, _ points: (Double, Double)...) -> RouteStep {
        RouteStep(instructions: instructions, points: points.map { point($0.0, $0.1) })
    }

    /// As MapKit hands them out: an empty first step, then each instruction at the end of
    /// its road. North 500 m, left (west) 400 m, right (north) 300 m into a roundabout,
    /// out to the east and 300 m to the destination.
    private static let town = RouteTracker(steps: [
        step("", (0, 0)),
        step("Turn left onto Talstraße", (0, 0), (0, 500)),
        step("Turn right onto Hauptstraße", (0, 500), (-400, 500)),
        step("Im Kreisverkehr die zweite Ausfahrt nehmen", (-400, 500), (-400, 800)),
        step("The destination is on your right", (-400, 800), (-100, 800)),
    ])

    /// Where the tracker puts a point `east` and `north` meters from the origin, within 40 m.
    private func locate(_ tracker: inout RouteTracker, _ east: Double, _ north: Double) throws -> RouteTracker.Position {
        let position = tracker.locate(Self.point(east, north), tolerance: 40)
        return try #require(position)
    }

    private func angle(_ maneuver: Maneuver) -> Double? {
        switch maneuver {
        case .turn(let angle), .roundabout(let angle): angle
        case .arrive: nil
        }
    }

    @Test func measuresTheRoute() {
        #expect(abs(Self.town.length - 1_500) < 5)
        #expect(Self.town.steps.count == 5)
    }

    @Test func turnsComeFromTheRoad() throws {
        let maneuvers = Self.town.maneuvers
        // The empty first step has no road before it.
        #expect(maneuvers[0] == .turn(nil))
        guard case .turn(let left?) = maneuvers[1], case .turn(let right?) = maneuvers[2] else {
            Issue.record("Expected two measured turns, got \(maneuvers)")
            return
        }
        #expect(abs(left + 90) < 2)
        #expect(abs(right - 90) < 2)
        #expect(maneuvers[4] == .arrive)
    }

    @Test func roundaboutsComeFromTheWords() {
        guard case .roundabout(let exit?) = Self.town.maneuvers[3] else {
            Issue.record("Expected a roundabout, got \(Self.town.maneuvers[3])")
            return
        }
        // Leaves to the east after coming in northbound.
        #expect(abs(exit - 90) < 2)
    }

    @Test func uTurnIsAboutFace() throws {
        let tracker = RouteTracker(steps: [
            Self.step("Make a U-turn", (0, 0), (0, 300)),
            Self.step("The destination is on your left", (0, 300), (0, 100)),
        ])
        let turn = try #require(angle(tracker.maneuvers[0]))
        #expect(abs(abs(turn) - 180) < 2)
    }

    @Test func followsAPositionAlongTheRoute() throws {
        var tracker = Self.town
        let position = try locate(&tracker, 5, 200)
        #expect(position.step == 1)
        #expect(abs(position.traveled - 200) < 2)
        #expect(abs(position.toStepEnd - 300) < 2)
        #expect(abs(position.remaining - 1_300) < 5)
        #expect(abs(position.offset - 5) < 1)

        let upcoming = tracker.upcoming(after: position)
        #expect(upcoming.instructions == "Turn left onto Talstraße")
        #expect(abs(upcoming.distance - 300) < 2)
        #expect(abs((angle(upcoming.maneuver) ?? 0) + 90) < 2)

        // Round the corner, the next instruction comes up.
        let later = try locate(&tracker, -200, 503)
        #expect(later.step == 2)
        #expect(tracker.upcoming(after: later).instructions == "Turn right onto Hauptstraße")
    }

    @Test func aDetourDoesNotDragThePosition() throws {
        var tracker = Self.town
        _ = tracker.locate(Self.point(0, 200), tolerance: 40)
        // 150 m off to the side, level with 450 m along: reported, but not followed.
        let off = try locate(&tracker, 150, 450)
        #expect(off.offset > 140)
        // Had it moved to 450 m, 100 m would be out of the window behind it.
        let back = try locate(&tracker, 0, 100)
        #expect(back.offset < 1)
        #expect(abs(back.traveled - 100) < 2)
    }

    @Test func looksOnlyALittleWayAhead() throws {
        // 5 km straight north in 100 m pieces, as a MapKit polyline would have.
        let points = (0...50).map { (0.0, Double($0) * 100) }
        var tracker = RouteTracker(steps: [RouteStep(instructions: "Arrive", points: points.map { Self.point($0.0, $0.1) })])
        let far = try locate(&tracker, 0, 3_000)
        // The window ends 2 km ahead (plus the piece that starts there), so 3 km is off it.
        #expect(far.offset > 800)
        let near = try locate(&tracker, 0, 50)
        #expect(abs(near.traveled - 50) < 2)
    }

    @Test func takesTheFirstPassOfARoadUsedTwice() throws {
        var tracker = RouteTracker(steps: [
            Self.step("Make a U-turn", (0, 0), (0, 300)),
            Self.step("The destination is on your left", (0, 300), (0, 0)),
        ])
        let position = try locate(&tracker, 2, 100)
        #expect(position.step == 0)
        #expect(abs(position.traveled - 100) < 2)
    }

    @Test func emptyRouteHasNoPosition() {
        var tracker = RouteTracker(steps: [])
        #expect(tracker.length == 0)
        #expect(tracker.locate(Self.point(0, 0), tolerance: 40) == nil)
    }
}

@Suite struct RoadDistanceTests {
    /// Foundation may put a no-break space between figure and unit.
    private func format(_ meters: Double, _ locale: String) -> String {
        RoadDistance.format(meters, locale: Locale(identifier: locale))
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test func metric() {
        #expect(format(-5, "en_IE") == "0 m")
        #expect(format(84, "en_IE") == "80 m")
        #expect(format(349, "en_IE") == "350 m")
        #expect(format(976, "en_IE") == "1 km")
        #expect(format(1_240, "en_IE") == "1.2 km")
        #expect(format(12_400, "en_IE") == "12 km")
        #expect(format(1_240, "de_DE") == "1,2 km")
    }

    @Test func feetAndMilesInTheUS() {
        #expect(format(30, "en_US") == "100 ft")
        #expect(format(120, "en_US") == "400 ft")
        #expect(format(500, "en_US") == "0.3 mi")
        #expect(format(20_000, "en_US") == "12 mi")
    }

    @Test func yardsAndMilesInTheUK() {
        #expect(format(50, "en_GB") == "50 yd")
        #expect(format(1_000, "en_GB") == "0.6 mi")
    }
}
