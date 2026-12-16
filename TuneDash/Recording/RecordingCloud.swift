import Foundation

/// The app's iCloud Drive folder, which the Files app shows under
/// iCloud Drive › TuneDash and which iCloud syncs to the user's other devices.
/// Record on the iPhone, watch on the iPad.
///
/// Drives are still recorded into the local Documents folder, so the crash
/// recovery in `GPXFile` keeps working and iCloud doesn't upload a growing
/// file every second. Once a recording is finished it moves here. Without
/// iCloud (signed out, or iCloud Drive turned off for TuneDash) recordings
/// stay on the device and move over once iCloud is back.
final class RecordingCloud {
    nonisolated static let containerID = "iCloud.com.be4th.TuneDash"

    /// The container's Documents folder, nil while iCloud isn't available.
    private(set) var folder: URL?
    /// Recordings in iCloud, from all of the user's devices.
    private(set) var recordings: [Recording] = []

    /// Called on the main actor when the folder or the recordings change.
    var changed: () -> Void = {}

    private var query: NSMetadataQuery?
    private var queryObservers: [NSObjectProtocol] = []
    private var identityObserver: NSObjectProtocol?
    private var hasLookedUp = false

    func start() {
        identityObserver = NotificationCenter.default.addObserver(
            forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                DebugLog.log(.recording, "iCloud account changed")
                self?.connect()
            }
        }
        connect()
    }

    private func connect() {
        Task {
            let folder = await Self.lookUpFolder()
            guard folder != self.folder || !hasLookedUp else { return }
            hasLookedUp = true
            self.folder = folder
            if folder == nil {
                DebugLog.log(.recording, "iCloud Drive isn't available. Recordings stay on this device")
                stopQuery()
                recordings = []
            } else {
                DebugLog.log(.recording, "iCloud Drive is available. Recordings sync to the user's devices")
                startQuery()
            }
            changed()
        }
    }

    /// Finds the container off the main thread: the first lookup can take a while.
    private nonisolated static func lookUpFolder() async -> URL? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let manager = FileManager.default
                guard manager.ubiquityIdentityToken != nil,
                      let container = manager.url(forUbiquityContainerIdentifier: containerID)
                else {
                    continuation.resume(returning: nil)
                    return
                }
                let documents = container.appending(path: "Documents", directoryHint: .isDirectory)
                try? manager.createDirectory(at: documents, withIntermediateDirectories: true)
                continuation.resume(returning: documents)
            }
        }
    }

    // MARK: - Listing

    /// Lists the `.gpx` files in the folder, including those not yet
    /// downloaded to this device, and follows changes from other devices.
    private func startQuery() {
        stopQuery()
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format: "%K LIKE[c] %@", NSMetadataItemFSNameKey, "*.gpx")
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            queryObservers.append(NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.readResults() }
            })
        }
        self.query = query
        query.start()
    }

    private func stopQuery() {
        query?.stop()
        query = nil
        queryObservers.forEach(NotificationCenter.default.removeObserver)
        queryObservers = []
    }

    private func readResults() {
        guard let query else { return }
        query.disableUpdates()
        defer { query.enableUpdates() }
        recordings = query.results.compactMap { result in
            guard let item = result as? NSMetadataItem,
                  let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL
            else { return nil }
            let created = item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date
            let modified = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date
            let size = item.value(forAttribute: NSMetadataItemFSSizeKey) as? NSNumber
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            return Recording(
                url: url, created: created, modified: modified,
                size: size?.int64Value ?? 0,
                storage: .iCloud(downloaded: status != NSMetadataUbiquitousItemDownloadingStatusNotDownloaded)
            )
        }
        changed()
    }

    // MARK: - Files

    /// Moves the finished recordings on this device to iCloud, all but `active`.
    func upload(except active: URL?) {
        guard let folder else { return }
        GPXFile.move(except: active, to: folder) { [weak self] in self?.changed() }
    }
}
