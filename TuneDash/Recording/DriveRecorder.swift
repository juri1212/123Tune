import CoreLocation
import Foundation
import Observation
import TuneProtocol
import TuneTrack

/// A recording in the Documents folder, finished or still running.
struct Recording: Identifiable, Equatable {
    let url: URL
    let startedAt: Date
    /// From creating the file to its last write.
    let duration: TimeInterval
    let size: Int64

    var id: URL { url }
}

/// Records drives as GPX files: one track point per GPS fix (about once a
/// second) with speed and course, plus the ignition's readings while live
/// data is arriving.
///
/// The files go to Documents, which the Files app shows under
/// On My iPhone › TuneDash. If the app is killed while recording, the next
/// launch closes the file and keeps every complete point.
@Observable
final class DriveRecorder {
    struct Session: Equatable {
        let url: URL
        let startedAt: Date
        /// Track points written so far.
        var points = 0
        /// Points that carry the ignition's readings.
        var ignitionPoints = 0
        /// Meters along the track, without the gaps between segments.
        var distance = 0.0
        var segments = 1
    }

    struct Summary: Equatable {
        let fileName: String
        let duration: TimeInterval
        let distance: Double
        let points: Int
        let ignitionPoints: Int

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

    @ObservationIgnored private var file: GPXFile?
    @ObservationIgnored private var lastFix: CLLocation?

    init() {
        GPXFile.closeInterrupted { [weak self] in self?.reload() }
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

    /// Closes the file, or removes it if no fix arrived.
    func stop() -> Summary? {
        guard let session, let file else { return nil }
        let summary = Summary(
            fileName: session.url.lastPathComponent,
            duration: Date.now.timeIntervalSince(session.startedAt),
            distance: session.distance,
            points: session.points,
            ignitionPoints: session.ignitionPoints
        )
        if summary.isSaved {
            file.finish { [weak self] in self?.reload() }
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

    func reload() {
        recordings = GPXFile.list()
    }

    func delete(_ recording: Recording) {
        guard recording.url != session?.url else { return }
        do {
            try FileManager.default.removeItem(at: recording.url)
            DebugLog.log(.recording, "Deleted \(recording.url.lastPathComponent)")
        } catch {
            DebugLog.log(.recording, "Couldn't delete \(recording.url.lastPathComponent): \(DebugLog.describe(error))")
        }
        reload()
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
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let stem = "Drive \(formatter.string(from: date))"
        var url = directory.appending(path: "\(stem).gpx")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appending(path: "\(stem) \(number).gpx")
            number += 1
        }
        return url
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
                let modified = values.contentModificationDate ?? .distantPast
                let created = values.creationDate ?? modified
                return Recording(
                    url: url, startedAt: created,
                    duration: max(0, modified.timeIntervalSince(created)),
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
