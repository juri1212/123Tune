import CoreLocation
import Foundation
import Observation
import TuneProtocol
import TuneTrack

/// A recording on this device or in iCloud Drive, finished or still running.
nonisolated struct Recording: Identifiable, Equatable, Sendable {
    enum Storage: Equatable {
        /// In the local Documents folder: still recording, waiting for iCloud,
        /// or iCloud is off.
        case device
        /// In iCloud Drive, and maybe not downloaded to this device yet.
        case iCloud(downloaded: Bool)
    }

    let url: URL
    let startedAt: Date
    /// From the start to the file's last write.
    let duration: TimeInterval
    let size: Int64
    var storage = Storage.device

    var id: URL { url }
    var name: String { url.lastPathComponent }
    var isDownloaded: Bool { storage != .iCloud(downloaded: false) }

    /// The start comes from the file name when it's one of ours: iCloud
    /// doesn't always keep the creation date on the other devices.
    init(url: URL, created: Date?, modified: Date?, size: Int64, storage: Storage = .device) {
        let modified = modified ?? created ?? .distantPast
        let start = GPXFile.startDate(fromName: url.lastPathComponent) ?? created ?? modified
        self.url = url
        self.startedAt = start
        self.duration = max(0, modified.timeIntervalSince(start))
        self.size = size
        self.storage = storage
    }
}

/// Records drives as GPX files: one track point per GPS fix (about once a
/// second) with speed and course, plus the ignition's readings while live
/// data is arriving.
///
/// The files are written to Documents, which the Files app shows under
/// On My iPhone › TuneDash. If the app is killed while recording, the next
/// launch closes the file and keeps every complete point. Finished
/// recordings then move to iCloud Drive when it's on (see `RecordingCloud`).
///
/// In demo mode nothing is recorded: stopping saves a sample drive that comes
/// with the app (see `startDemo`).
@Observable
final class DriveRecorder {
    struct Session: Equatable {
        /// Nil for a demo recording, whose file is only written when it stops.
        let url: URL?
        let startedAt: Date
        /// Track points written so far.
        var points = 0
        /// Points that carry the ignition's readings.
        var ignitionPoints = 0
        /// Meters along the track, without the gaps between segments.
        var distance = 0.0
        var segments = 1
        var isDemo = false
    }

    struct Summary: Equatable {
        let fileName: String
        let duration: TimeInterval
        let distance: Double
        let points: Int
        let ignitionPoints: Int
        /// The sample drive, saved by a demo recording.
        var isDemo = false

        /// A recording without a single GPS fix isn't kept.
        var isSaved: Bool { points > 0 }
    }

    private(set) var session: Session?
    /// Newest first.
    private(set) var recordings: [Recording] = []

    var isRecording: Bool { session != nil }

    /// Fixes less accurate than this, in meters, are left out of the track.
    static let maxAccuracy: CLLocationAccuracy = 50
    /// A longer pause between fixes, such as while the app was in the
    /// background, starts a new track segment.
    static let segmentGap: TimeInterval = 10

    /// Whether finished recordings go to iCloud Drive.
    private(set) var usesICloud = false

    @ObservationIgnored private var file: GPXFile?
    @ObservationIgnored private var lastFix: CLLocation?
    @ObservationIgnored private let cloud = RecordingCloud()
    @ObservationIgnored private var demoCreator = ""

    init() {
        cloud.changed = { [weak self] in self?.reload() }
        GPXFile.closeInterrupted { [weak self] in self?.reload() }
        // Queued after the cleanup above, so only closed files move to iCloud.
        cloud.start()
    }

    /// - Parameters:
    ///   - creator: the app and its version, for the GPX `creator` attribute.
    ///   - source: where the data comes from, for the track's `src`.
    func start(creator: String, source: String) {
        guard session == nil else { return }
        let now = Date.now
        let url = GPXFile.newURL(startingAt: now)
        let name = "Drive " + now.formatted(date: .abbreviated, time: .shortened)
        let header = GPX.header(creator: creator, name: name, source: source, time: now)
        file = GPXFile(url: url, header: header) { [weak self] in self?.reload() }
        session = Session(url: url, startedAt: now)
        lastFix = nil
        DebugLog.log(.recording, "Recording started: \(url.lastPathComponent)")
    }

    /// Starts a demo recording, for trying TuneDash without a car or GPS:
    /// nothing is recorded, and stopping saves the sample drive that comes
    /// with the app, timed to end at that moment.
    func startDemo(creator: String) {
        guard session == nil else { return }
        demoCreator = creator
        session = Session(url: nil, startedAt: .now, isDemo: true)
        DebugLog.log(.recording, "Demo recording started")
    }

    /// Adds a fix to the track. `ignition` is nil when no live data is arriving.
    func add(_ fix: CLLocation, ignition: LiveData?) {
        guard var session, let file else { return }
        // Skip inaccurate fixes, and the cached one Core Location may deliver first.
        guard fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= Self.maxAccuracy,
              fix.timestamp >= session.startedAt.addingTimeInterval(-1)
        else { return }
        if let lastFix {
            guard fix.timestamp > lastFix.timestamp else { return }
            if fix.timestamp.timeIntervalSince(lastFix.timestamp) > Self.segmentGap {
                file.append(GPX.segmentBreak)
                session.segments += 1
            } else {
                session.distance += fix.distance(from: lastFix)
            }
        }
        file.append(GPX.point(TrackPoint(fix, ignition: ignition)))
        session.points += 1
        if ignition != nil { session.ignitionPoints += 1 }
        lastFix = fix
        self.session = session
    }

    /// Closes the file, or removes it if no fix arrived. A demo recording
    /// saves the sample drive.
    func stop() -> Summary? {
        guard let session else { return nil }
        if session.isDemo {
            self.session = nil
            return saveDemoDrive()
        }
        guard let file, let url = session.url else { return nil }
        let summary = Summary(
            fileName: url.lastPathComponent,
            duration: Date.now.timeIntervalSince(session.startedAt),
            distance: session.distance,
            points: session.points,
            ignitionPoints: session.ignitionPoints
        )
        if summary.isSaved {
            file.finish { [weak self] in
                self?.reload()
                self?.cloud.upload(except: self?.session?.url)
            }
            DebugLog.log(.recording, "Recording stopped after \(Int(summary.duration)) s: \(summary.points) points, \(summary.ignitionPoints) with ignition data, \(session.segments) segment(s)")
        } else {
            file.discard { [weak self] in self?.reload() }
            DebugLog.log(.recording, "Recording stopped after \(Int(summary.duration)) s without a usable GPS fix. File removed")
        }
        self.session = nil
        self.file = nil
        lastFix = nil
        return summary
    }

    /// Lists the recordings on this device and in iCloud.
    func reload() {
        let local = GPXFile.list()
        // A file that's moving to iCloud can show up in both places for a moment.
        let localNames = Set(local.map(\.name))
        recordings = (local + cloud.recordings.filter { !localNames.contains($0.name) })
            .sorted { $0.startedAt > $1.startedAt }
        let usesICloud = cloud.folder != nil
        guard usesICloud != self.usesICloud else { return }
        self.usesICloud = usesICloud
        // iCloud just became available: move what was recorded without it.
        if usesICloud { cloud.upload(except: session?.url) }
    }

    /// Writes the sample drive with its times moved to end now, as if it had
    /// just been recorded.
    private func saveDemoDrive() -> Summary? {
        let points: [TrackPoint]
        do {
            guard let template = Bundle.main.url(forResource: "DemoDrive", withExtension: "gpx") else {
                throw CocoaError(.fileNoSuchFile)
            }
            points = try GPX.read(contentsOf: template).segments.flatMap { $0 }
        } catch {
            DebugLog.log(.recording, "Couldn't read the demo drive: \(DebugLog.describe(error))")
            return nil
        }
        guard let first = points.first, let last = points.last else { return nil }
        let shift = Date.now.timeIntervalSince(last.time)
        let start = first.time.addingTimeInterval(shift)
        var text = GPX.header(
            creator: demoCreator,
            name: "Demo drive " + start.formatted(date: .abbreviated, time: .shortened),
            source: "TuneDash demo: a sample drive with simulated speed and ignition data. Route © OpenStreetMap contributors",
            time: start
        )
        var distance = 0.0
        var previous: CLLocation?
        for var point in points {
            point.time.addTimeInterval(shift)
            text += GPX.point(point)
            let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
            distance += previous.map { location.distance(from: $0) } ?? 0
            previous = location
        }
        text += GPX.footer

        let url = GPXFile.newURL(startingAt: start)
        GPXFile.write(text, to: url, created: start) { [weak self] in
            self?.reload()
            self?.cloud.upload(except: self?.session?.url)
        }
        let summary = Summary(
            fileName: url.lastPathComponent,
            duration: last.time.timeIntervalSince(first.time),
            distance: distance,
            points: points.count,
            ignitionPoints: points.count { $0.ignition != nil },
            isDemo: true
        )
        DebugLog.log(.recording, "Demo recording stopped, saved the sample drive as \(summary.fileName)")
        return summary
    }

    func delete(_ recording: Recording) {
        guard recording.url != session?.url else { return }
        recordings.removeAll { $0.id == recording.id }
        GPXFile.delete(recording.url) { [weak self] in self?.reload() }
    }
}

private extension TrackPoint {
    init(_ fix: CLLocation, ignition: LiveData?) {
        self.init(
            time: fix.timestamp,
            latitude: fix.coordinate.latitude,
            longitude: fix.coordinate.longitude,
            elevation: fix.verticalAccuracy > 0 ? fix.altitude : nil,
            speed: fix.speed >= 0 ? fix.speed : nil,
            course: fix.course >= 0 ? fix.course : nil,
            ignition: ignition
        )
    }
}

// MARK: - Files

/// One recording's file, written on a serial background queue. All recording
/// file work shares that queue, so the cleanup at launch finishes before a
/// new recording starts writing.
nonisolated final class GPXFile: @unchecked Sendable {
    static let directory = URL.documentsDirectory

    private static let queue = DispatchQueue(label: "TuneDash.GPXFile", qos: .utility)

    let url: URL
    // Only touched on `queue`.
    private var handle: FileHandle?

    /// Creates the file with `header`, then calls `created` on the main actor.
    init(url: URL, header: String, created: @escaping @MainActor @Sendable () -> Void) {
        self.url = url
        Self.queue.async {
            do {
                try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
                guard FileManager.default.createFile(atPath: url.path, contents: Data(header.utf8)) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let handle = try FileHandle(forWritingTo: url)
                try handle.seekToEnd()
                self.handle = handle
            } catch {
                Self.log("Couldn't create \(url.lastPathComponent): \(DebugLog.describe(error))")
            }
            Task { @MainActor in created() }
        }
    }

    func append(_ text: String) {
        let data = Data(text.utf8)
        Self.queue.async {
            guard let handle = self.handle else { return }
            do {
                try handle.write(contentsOf: data)
            } catch {
                // Stop here. The next launch closes the file after the last complete point.
                Self.log("Writing \(self.url.lastPathComponent) failed, recording no further points: \(DebugLog.describe(error))")
                try? handle.close()
                self.handle = nil
            }
        }
    }

    /// Appends the footer and closes the file.
    func finish(then done: @escaping @MainActor @Sendable () -> Void) {
        Self.queue.async {
            if let handle = self.handle {
                do {
                    try handle.write(contentsOf: Data(GPX.footer.utf8))
                    try handle.close()
                } catch {
                    Self.log("Closing \(self.url.lastPathComponent) failed: \(DebugLog.describe(error))")
                }
                self.handle = nil
            }
            Task { @MainActor in done() }
        }
    }

    /// Writes a whole recording at once, dated from `created` to now, then
    /// calls `done` on the main actor.
    static func write(_ text: String, to url: URL, created: Date, then done: @escaping @MainActor @Sendable () -> Void) {
        queue.async {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try Data(text.utf8).write(to: url, options: .withoutOverwriting)
                // The list takes the drive's start and length from these dates.
                try FileManager.default.setAttributes([.creationDate: created, .modificationDate: Date.now], ofItemAtPath: url.path)
            } catch {
                log("Couldn't write \(url.lastPathComponent): \(DebugLog.describe(error))")
            }
            Task { @MainActor in done() }
        }
    }

    /// Closes and removes the file.
    func discard(then done: @escaping @MainActor @Sendable () -> Void) {
        Self.queue.async {
            try? self.handle?.close()
            self.handle = nil
            try? FileManager.default.removeItem(at: self.url)
            Task { @MainActor in done() }
        }
    }

    /// `Drive 2026-12-01 07-55-12.gpx`, in local time, with a number added if taken.
    static func newURL(startingAt date: Date) -> URL {
        let stem = "Drive \(nameFormatter().string(from: date))"
        var url = directory.appending(path: "\(stem).gpx")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appending(path: "\(stem) \(number).gpx")
            number += 1
        }
        return url
    }

    private static func nameFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter
    }

    /// The start of a recording named by `newURL`, such as `Drive 2026-12-01 07-55-12 2.gpx`.
    static func startDate(fromName name: String) -> Date? {
        guard name.hasPrefix("Drive "), name.count >= 25 else { return nil }
        let stamp = name.dropFirst(6).prefix(19)
        return nameFormatter().date(from: String(stamp))
    }

    /// The `.gpx` files in Documents, newest first.
    static func list() -> [Recording] {
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )) ?? []
        return urls
            .filter { $0.pathExtension.lowercased() == "gpx" }
            .compactMap { url -> Recording? in
                guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
                return Recording(
                    url: url, created: values.creationDate, modified: values.contentModificationDate,
                    size: Int64(values.fileSize ?? 0)
                )
            }
            .sorted { $0.startedAt > $1.startedAt }
    }

    /// Closes recordings that were cut off because the app was killed: keeps
    /// every complete point and adds the footer, or removes a file without
    /// any point. Then calls `done` on the main actor.
    static func closeInterrupted(then done: @escaping @MainActor @Sendable () -> Void) {
        queue.async {
            for recording in list() {
                closeIfInterrupted(recording.url)
            }
            Task { @MainActor in done() }
        }
    }

    /// Moves the `.gpx` files in Documents, all but `active`, to iCloud Drive's
    /// `folder`. Queued after the recording's own file work, so only closed
    /// files move. Then calls `done` on the main actor.
    static func move(except active: URL?, to folder: URL, then done: @escaping @MainActor @Sendable () -> Void) {
        queue.async {
            var moved = 0
            for recording in list() where recording.url != active {
                let name = recording.name
                let target = freeURL(for: name, in: folder)
                do {
                    try FileManager.default.setUbiquitous(true, itemAt: recording.url, destinationURL: target)
                    moved += 1
                } catch {
                    log("Couldn't move \(name) to iCloud: \(DebugLog.describe(error))")
                }
            }
            if moved > 0 { log("Moved \(moved) recording(s) to iCloud Drive") }
            Task { @MainActor in done() }
        }
    }

    /// `folder/name`, with a number added if iCloud already has a file of that
    /// name, on this device or only in the cloud (then shown as `.name.icloud`).
    private static func freeURL(for name: String, in folder: URL) -> URL {
        let stem = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        var candidate = name
        var number = 2
        while FileManager.default.fileExists(atPath: folder.appending(path: candidate).path)
            || FileManager.default.fileExists(atPath: folder.appending(path: ".\(candidate).icloud").path) {
            candidate = "\(stem) \(number).\(pathExtension)"
            number += 1
        }
        return folder.appending(path: candidate)
    }

    /// Removes a recording, local or in iCloud (there from all devices).
    /// Coordinated, so iCloud learns of it; that can wait on iCloud, so it
    /// runs off the recording queue. Then calls `done` on the main actor.
    static func delete(_ url: URL, then done: @escaping @MainActor @Sendable () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var coordinationError: NSError?
            var removeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &coordinationError) { url in
                do {
                    try FileManager.default.removeItem(at: url)
                } catch {
                    removeError = error
                }
            }
            if let error = coordinationError ?? removeError {
                log("Couldn't delete \(url.lastPathComponent): \(DebugLog.describe(error))")
            } else {
                log("Deleted \(url.lastPathComponent)")
            }
            Task { @MainActor in done() }
        }
    }

    private static func closeIfInterrupted(_ url: URL) {
        let name = url.lastPathComponent
        do {
            let handle = try FileHandle(forUpdating: url)
            defer { try? handle.close() }
            let size = try handle.seekToEnd()
            try handle.seek(toOffset: size > 64 ? size - 64 : 0)
            guard let tail = try handle.readToEnd(), !GPX.isComplete(tail: tail) else { return }

            try handle.seek(toOffset: 0)
            let data = try handle.readToEnd() ?? Data()
            // Leave other apps' files alone.
            guard data.prefix(1024).range(of: Data(#"creator="TuneDash"#.utf8)) != nil else { return }

            guard let keep = GPX.recoverableLength(of: data) else {
                try FileManager.default.removeItem(at: url)
                log("Removed interrupted recording \(name): it had no GPS fix")
                return
            }
            let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            try handle.truncate(atOffset: UInt64(keep))
            try handle.write(contentsOf: Data(GPX.footer.utf8))
            // Keep the last point's write time as the file's date, so the list shows the drive's length.
            if let modified {
                var values = URLResourceValues()
                values.contentModificationDate = modified
                var url = url
                try? url.setResourceValues(values)
            }
            log("Closed interrupted recording \(name), kept \(keep) of \(data.count) bytes")
        } catch {
            log("Couldn't check \(name): \(DebugLog.describe(error))")
        }
    }

    private static func log(_ message: String) {
        Task { @MainActor in DebugLog.log(.recording, message) }
    }
}
