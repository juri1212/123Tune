import CoreLocation
import Foundation
import MapKit
import Observation
import TuneTrack

/// What the recordings lists show about a drive besides its date: the town it
/// started in and how far it went.
///
/// Both come from the GPX file, which is read once per recording. The town comes
/// from Apple's geocoder (MapKit), asked once for the start of each drive, or
/// taken from an earlier drive that started nearby. The results stay in a small
/// cache on this device, so the lists neither read the files nor ask Apple again.
///
/// Rows ask for their own recording when they appear, so only the drives on
/// screen are read. A recording that's only in iCloud so far is downloaded
/// first; the files are small, and the iCloud listing updates once it's here.
@Observable
final class RecordingDetails {
    nonisolated struct Entry: Codable, Equatable, Sendable {
        /// The file's size when it was read. Another size means the file changed.
        var size: Int64
        /// Meters along the track, not counting the gaps between segments, as
        /// in the replay. Nil for a file without a GPS track.
        var distance: Double?
        /// The first GPS fix.
        var startLatitude: Double?
        var startLongitude: Double?
        /// The town or city at the start. Empty if Apple knows none there,
        /// nil until looked up.
        var place: String?

        var start: CLLocationCoordinate2D? {
            guard let startLatitude, let startLongitude else { return nil }
            return CLLocationCoordinate2D(latitude: startLatitude, longitude: startLongitude)
        }
    }

    /// By file name.
    private(set) var entries: [String: Entry]

    /// A drive starting this close to an earlier one, in meters, gets the same
    /// town without asking Apple again: most drives start at home.
    static let nearby: CLLocationDistance = 250
    /// After a failed lookup, such as without a network, the next try waits this long.
    static let retryDelay: TimeInterval = 60

    @ObservationIgnored private var reading: Set<String> = []
    @ObservationIgnored private var downloading: Set<URL> = []
    @ObservationIgnored private var placeQueue: [String] = []
    @ObservationIgnored private var isLookingUp = false
    @ObservationIgnored private var retryAt = Date.distantPast

    nonisolated private static let file = URL.cachesDirectory.appending(path: "RecordingDetails.json")
    nonisolated private static let saveQueue = DispatchQueue(label: "TuneDash.RecordingDetails", qos: .utility)

    init() {
        entries = (try? JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: Self.file))) ?? [:]
    }

    /// The recording's details, nil until its file has been read.
    func entry(for recording: Recording) -> Entry? {
        guard let entry = entries[recording.name], entry.size == recording.size else { return nil }
        return entry
    }

    /// Reads the recording's file and looks up its town, unless that's done.
    func load(_ recording: Recording) {
        let name = recording.name
        if let entry = entry(for: recording) {
            if entry.place == nil, entry.start != nil { lookUpPlace(name) }
            return
        }
        // Without a GPS track there's neither a town nor a distance to show.
        guard recording.hasTrack, !reading.contains(name) else { return }
        guard recording.isDownloaded else {
            if downloading.insert(recording.url).inserted {
                try? FileManager.default.startDownloadingUbiquitousItem(at: recording.url)
            }
            return
        }
        reading.insert(name)
        let url = recording.url, size = recording.size
        Task {
            let entry = await Task.detached(priority: .utility) { Self.read(url, size: size) }.value
            reading.remove(name)
            // Nil if the file couldn't be read at all; the next time the row appears tries again.
            guard let entry else { return }
            entries[name] = entry
            save()
            if entry.start != nil { lookUpPlace(name) }
        }
    }

    /// Drops a deleted recording's details.
    func forget(_ recording: Recording) {
        guard entries.removeValue(forKey: recording.name) != nil else { return }
        save()
    }

    // MARK: - Reading

    /// The distance and start of the track in `url`. An entry without them for
    /// a file without a track, so it isn't read again; nil if it couldn't be read.
    nonisolated private static func read(_ url: URL, size: Int64) -> Entry? {
        var coordinationError: NSError?
        var result: Result<GPXTrack, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { url in
            result = Result { try GPX.read(contentsOf: url) }
        }
        guard coordinationError == nil, let result else { return nil }
        var entry = Entry(size: size)
        switch result {
        case .success(let track):
            // A drive recorded without any GPS fix has readings but no points.
            if let timeline = TrackTimeline(track), let first = timeline.points.first {
                entry.distance = timeline.totalDistance
                entry.startLatitude = first.latitude
                entry.startLongitude = first.longitude
            }
        case .failure(is GPXReadError):
            break
        case .failure:
            // Gone or unreadable for now, rather than not a track.
            return nil
        }
        return entry
    }

    // MARK: - Places

    private func lookUpPlace(_ name: String) {
        guard Date.now >= retryAt, !placeQueue.contains(name) else { return }
        placeQueue.append(name)
        guard !isLookingUp else { return }
        isLookingUp = true
        Task {
            await lookUpQueuedPlaces()
            isLookingUp = false
        }
    }

    /// One request at a time: Apple's geocoder turns away apps that send many at once.
    private func lookUpQueuedPlaces() async {
        while !placeQueue.isEmpty {
            let name = placeQueue.removeFirst()
            guard let entry = entries[name], entry.place == nil, let start = entry.start else { continue }
            let place: String
            if let known = knownPlace(near: start) {
                place = known
            } else {
                switch await PlaceLookup.town(at: start) {
                case .found(let town):
                    place = town
                case .none:
                    place = ""
                case .failed(let error):
                    DebugLog.log(.recording, "Couldn't look up where a drive started: \(DebugLog.describe(error))")
                    retryAt = .now.addingTimeInterval(Self.retryDelay)
                    placeQueue.removeAll()
                    return
                }
            }
            // The file may have been deleted or replaced meanwhile.
            guard entries[name] == entry else { continue }
            entries[name]?.place = place
            save()
        }
    }

    /// The town of an earlier drive that started near `coordinate`.
    private func knownPlace(near coordinate: CLLocationCoordinate2D) -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return entries.values.first { entry in
            guard entry.place != nil, let start = entry.start else { return false }
            return CLLocation(latitude: start.latitude, longitude: start.longitude).distance(from: location) <= Self.nearby
        }?.place
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        Self.saveQueue.async {
            try? data.write(to: Self.file, options: .atomic)
        }
    }
}

/// The town or city at a spot, from Apple's geocoder. Needs the network.
enum PlaceLookup {
    enum Result {
        case found(String)
        /// Apple knows no town there, such as out at sea.
        case none
        case failed(Error)
    }

    static func town(at coordinate: CLLocationCoordinate2D) async -> Result {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if #available(iOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: location) else { return .none }
            do {
                let items = try await request.mapItems
                return items.lazy.compactMap { $0.addressRepresentations?.cityName }.first.map(Result.found) ?? .none
            } catch let error as MKError where error.code == .placemarkNotFound {
                return .none
            } catch {
                return .failed(error)
            }
        } else {
            return await legacyTown(at: location)
        }
    }

    /// Before iOS 26, MapKit had no reverse geocoding; Core Location's did it.
    @available(iOS, deprecated: 26, message: "Use MKReverseGeocodingRequest")
    private static func legacyTown(at location: CLLocation) async -> Result {
        do {
            let placemarks = try await CLGeocoder().reverseGeocodeLocation(location)
            return placemarks.lazy.compactMap(\.locality).first.map(Result.found) ?? .none
        } catch let error as CLError where error.code == .geocodeFoundNoResult {
            return .none
        } catch {
            return .failed(error)
        }
    }
}
