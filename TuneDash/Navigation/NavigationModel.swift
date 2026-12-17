import CoreLocation
import Foundation
import MapKit
import Observation
import TuneDashCore

/// Shows the next turn on the dashboard, with routes from Apple Maps.
///
/// iOS doesn't let one app read another app's navigation, so TuneDash asks
/// MapKit for its own route and follows it with the GPS: it shows the next
/// instruction and the distance to it, and asks for a new route when the car
/// leaves the planned one. The fixes are the dashboard's own (`LocationTracker`,
/// fed in by `DashboardModel`), so like the speed readout it pauses while
/// TuneDash is in the background, unless a drive is recording.
///
/// Neither the destination nor the location goes into the debug log.
@Observable
final class NavigationModel {
    enum Phase: Equatable {
        case idle
        /// Waiting for location access or a GPS fix.
        case locating
        /// Looking up the place or the route.
        case routing
        case guiding
        /// Off the route; a new one is on its way.
        case rerouting
        case arrived
        case failed(String)
    }

    struct Guidance: Equatable {
        var maneuver: Maneuver
        var instructions: String
        /// Meters to the maneuver.
        var distance: CLLocationDistance
        var remainingDistance: CLLocationDistance
        var remainingTime: TimeInterval
    }

    private(set) var phase: Phase = .idle
    private(set) var destinationName: String?
    private(set) var destination: MKMapItem?
    private(set) var guidance: Guidance?
    /// The latest usable fix, also to rank places nearby first in the search.
    @ObservationIgnored private(set) var location: CLLocation?

    var isActive: Bool { phase != .idle }

    /// On the way somewhere: not yet arrived and not given up.
    var isUnderway: Bool {
        switch phase {
        case .locating, .routing, .guiding, .rerouting: true
        case .idle, .arrived, .failed: false
        }
    }

    /// Whether TuneDash may use the location, for the search sheet.
    var access: LocationTracker.Access { gps.access }

    /// A fix less accurate than this doesn't move the position on the route.
    static let usableAccuracy: CLLocationAccuracy = 100
    /// Fixes in a row off the route before asking for a new one.
    static let offRouteFixes = 3
    /// Seconds between route requests, to stay clear of MapKit's throttling.
    static let routeInterval: TimeInterval = 10
    /// Meters from the end of the route that count as arrived.
    static let arrivalDistance: CLLocationDistance = 30
    /// Being this close to the destination itself also counts as arrived,
    /// for a car that leaves the route into a car park. Only near the end of
    /// the route, so passing close by on the way doesn't count.
    static let destinationRadius: CLLocationDistance = 50
    static let destinationRadiusRouteLeft: CLLocationDistance = 250
    /// Seconds a fix stays good enough to route from. iOS hands out its last
    /// known location first, and a parked phone may not get a new fix soon;
    /// if the car did move, the first fixes off the route ask for a new one.
    static let routeFixAge: TimeInterval = 120

    @ObservationIgnored private let gps: LocationTracker
    @ObservationIgnored private var route: MKRoute?
    @ObservationIgnored private var tracker: RouteTracker?
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var directions: MKDirections?
    @ObservationIgnored private var lastRouteRequest: Date?
    @ObservationIgnored private var offRouteCount = 0
    /// Bumped by every request and by `stop()`, so a late answer is dropped.
    @ObservationIgnored private var generation = 0

    init(location: LocationTracker) {
        gps = location
    }

    /// Asks for location access the first time, so the search can rank places
    /// nearby first and a route can start from where the car is.
    func prepareSearch() {
        gps.requestAccess()
    }

    /// Looks up the place, then routes to it from where the car is.
    func navigate(to completion: MKLocalSearchCompletion) {
        stop(logging: false)
        log("Route requested")
        destinationName = completion.title
        switch gps.access {
        case .denied:
            fail(Self.deniedMessage)
            return
        case .approximate:
            log("Location is approximate only")
            fail(Self.approximateMessage)
            return
        case .notDetermined:
            phase = .locating
            gps.requestAccess()
        case .allowed:
            phase = .routing
        }
        let generation = generation
        lookup = Task {
            do {
                let response = try await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start()
                guard generation == self.generation else { return }
                guard let item = response.mapItems.first else {
                    fail("Apple Maps doesn't know where this place is.")
                    return
                }
                destination = item
                requestRoute()
            } catch {
                guard generation == self.generation else { return }
                log("Place lookup failed: \(error.localizedDescription)")
                fail(Self.message(for: error))
            }
        }
    }

    func stop() {
        stop(logging: true)
    }

    // MARK: Location

    /// Takes a GPS fix: routes from it while waiting for one, else moves along the route.
    func locationUpdated(_ fix: CLLocation) {
        guard fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= Self.usableAccuracy else { return }
        location = fix
        switch phase {
        case .locating, .routing:
            requestRoute()
        case .guiding, .rerouting:
            update(with: fix)
        case .idle, .arrived, .failed:
            break
        }
    }

    /// Gives up a route when location access is taken away. Once it's allowed,
    /// the fixes that follow start the route.
    func accessChanged(to access: LocationTracker.Access) {
        guard isUnderway else { return }
        switch access {
        case .denied:
            fail(Self.deniedMessage)
        case .approximate:
            log("Location is approximate only")
            fail(Self.approximateMessage)
        case .notDetermined, .allowed:
            break
        }
    }

    // MARK: Routing

    /// Asks MapKit for a route from the latest fix, or waits for one.
    private func requestRoute() {
        guard let destination, directions == nil else { return }
        guard let location, location.timestamp.timeIntervalSinceNow > -Self.routeFixAge else {
            if phase == .routing { phase = .locating }
            return
        }
        if tracker == nil { phase = .routing }
        generation += 1
        let generation = generation
        lastRouteRequest = .now

        let request = MKDirections.Request()
        request.source = Self.mapItem(at: location)
        request.destination = destination
        request.transportType = .automobile
        let directions = MKDirections(request: request)
        self.directions = directions
        Task {
            do {
                let response = try await directions.calculate()
                guard generation == self.generation else { return }
                self.directions = nil
                guard let route = response.routes.first else { throw MKError(.directionsNotFound) }
                follow(route)
            } catch {
                guard generation == self.generation else { return }
                self.directions = nil
                log("Route request failed: \(error.localizedDescription)")
                // Without a route yet, give up. While rerouting, keep the old
                // route and try again after the next few fixes off it.
                if tracker == nil { fail(Self.message(for: error)) }
            }
        }
    }

    private func follow(_ route: MKRoute) {
        let rerouted = tracker != nil
        self.route = route
        tracker = RouteTracker(route: route)
        offRouteCount = 0
        phase = .guiding
        let km = String(format: "%.1f km", route.distance / 1000)
        log("\(rerouted ? "New route" : "Route"): \(route.steps.count) steps, \(km), \(Int(route.expectedTravelTime / 60)) min")
        if let location { update(with: location) }
    }

    /// Moves along the route with a new fix.
    private func update(with location: CLLocation) {
        guard let route, var tracker else { return }
        let point = MKMapPoint(location.coordinate)
        // Allow for the fix's own error, within reason.
        let tolerance = 40 + min(location.horizontalAccuracy, 40)
        let position = tracker.locate(point, tolerance: tolerance)
        self.tracker = tracker

        if let destination,
           Self.location(of: destination).distance(from: location) < Self.destinationRadius,
           (position?.remaining ?? 0) < Self.destinationRadiusRouteLeft {
            arrive()
            return
        }
        guard let position, position.offset <= tolerance else {
            offRouteCount += 1
            guard offRouteCount >= Self.offRouteFixes else { return }
            if phase == .guiding {
                log("Off the route for \(offRouteCount) fixes, \(Int(position?.offset ?? 0)) m away. Asking for a new route")
                phase = .rerouting
            }
            let waited = lastRouteRequest.map { Date.now.timeIntervalSince($0) } ?? .infinity
            if waited >= Self.routeInterval { requestRoute() }
            return
        }
        offRouteCount = 0
        if position.remaining < Self.arrivalDistance {
            arrive()
            return
        }
        let upcoming = tracker.upcoming(after: position)
        let share = tracker.length > 0 ? position.remaining / tracker.length : 0
        guidance = Guidance(
            maneuver: upcoming.maneuver,
            instructions: upcoming.instructions,
            distance: upcoming.distance,
            remainingDistance: position.remaining,
            remainingTime: route.expectedTravelTime * share
        )
        // Back on the old route before the new one came: carry on with it.
        if phase == .rerouting, directions == nil { phase = .guiding }
    }

    private func arrive() {
        log("Arrived")
        endRouting()
        guidance = nil
        phase = .arrived
    }

    private func fail(_ message: String) {
        endRouting()
        guidance = nil
        phase = .failed(message)
    }

    private func stop(logging: Bool) {
        if logging, isActive { log("Route ended") }
        endRouting()
        phase = .idle
        destinationName = nil
        destination = nil
        guidance = nil
    }

    /// Cancels requests and forgets the route, but keeps what's on screen.
    private func endRouting() {
        generation += 1
        lookup?.cancel()
        lookup = nil
        directions?.cancel()
        directions = nil
        route = nil
        tracker = nil
        offRouteCount = 0
        lastRouteRequest = nil
    }

    // MARK: Helpers

    private static let deniedMessage = "Allow location access for TuneDash in Settings."
    private static let approximateMessage = "Turn on Precise Location for TuneDash in Settings."

    private static func message(for error: any Error) -> String {
        if let error = error as? MKError {
            switch error.code {
            case .loadingThrottled: return "Too many route requests. Try again in a minute."
            case .directionsNotFound: return "Apple Maps has no driving route there."
            case .placemarkNotFound: return "Apple Maps doesn't know where this place is."
            case .serverFailure: return "Apple Maps can't be reached. Check the internet connection."
            default: break
            }
        }
        if (error as NSError).domain == NSURLErrorDomain {
            return "Apple Maps can't be reached. Check the internet connection."
        }
        return "Couldn't get a route."
    }

    private static func mapItem(at location: CLLocation) -> MKMapItem {
        if #available(iOS 26, *) {
            MKMapItem(location: location, address: nil)
        } else {
            MKMapItem(placemark: MKPlacemark(coordinate: location.coordinate))
        }
    }

    static func location(of item: MKMapItem) -> CLLocation {
        if #available(iOS 26, *) {
            item.location
        } else {
            CLLocation(latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)
        }
    }

    private func log(_ message: String) {
        DebugLog.log(.navigation, message)
    }
}

#if DEBUG
extension NavigationModel {
    /// Puts the model in a state, for previews.
    func showForPreview(_ phase: Phase, guidance: Guidance? = nil, destinationName: String = "Mercedes-Benz Museum") {
        self.phase = phase
        self.guidance = guidance
        self.destinationName = destinationName
    }
}

extension NavigationModel.Guidance {
    static let sample = NavigationModel.Guidance(
        maneuver: .turn(-92),
        instructions: "Turn left onto Talstraße",
        distance: 340,
        remainingDistance: 1_625,
        remainingTime: 290
    )
}
#endif
