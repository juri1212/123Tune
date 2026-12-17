import CoreLocation
import MapKit
import Observation

/// Search suggestions from Apple Maps as the user types a destination.
@Observable
final class PlaceSearch: NSObject {
    private(set) var results: [MKLocalSearchCompletion] = []
    /// The query the current `results` answer, so the sheet can tell
    /// "no results" from "still searching".
    private(set) var answeredQuery: String?

    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    /// Searches for `query`, ranking places near `location` first.
    func update(_ query: String, near location: CLLocation?) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            completer.cancel()
            results = []
            answeredQuery = nil
            return
        }
        if let location {
            completer.region = MKCoordinateRegion(center: location.coordinate, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        completer.queryFragment = query
    }
}

extension PlaceSearch: MKLocalSearchCompleterDelegate {
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results
        answeredQuery = completer.queryFragment
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        results = []
        answeredQuery = completer.queryFragment
    }
}
