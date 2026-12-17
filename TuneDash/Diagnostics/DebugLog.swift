import CoreTransferable
import Foundation
import OSLog
import UniformTypeIdentifiers

/// The app's debug log.
///
/// Every line goes to the unified log (Console.app shows it while the iPhone
/// is plugged into a Mac) and to a file in Application Support, which
/// Settings → Debug log shares as a text file. That also works in TestFlight
/// and App Store builds. The file rotates at 4 MB and one older file is kept,
/// so the log stays under about 8 MB.
final class DebugLog {
    enum Category: String {
        case app, bluetooth, tcp, link, data, gps, motion, recording, navigation
    }

    struct Entry: Identifiable {
        let id: Int
        let text: String
    }

    static let shared = DebugLog()

    /// UserDefaults key. When set, every received packet is logged, not only
    /// the first ones after each connect.
    static let everyPacketKey = "debug.logEveryPacket"

    static var logsEveryPacket: Bool {
        UserDefaults.standard.bool(forKey: everyPacketKey)
    }

    static func log(_ category: Category, _ message: String) {
        shared.write(category, message)
    }

    /// The latest lines, oldest first, for the in-app viewer.
    private(set) var recent: [Entry] = []

    private static let recentLimit = 500
    private let file = LogFile()
    private var loggers: [Category: Logger] = [:]
    private var nextID = 0
    private let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    private init() {
        write(.app, "=== Session start · \(Self.environment) ===")
    }

    func write(_ category: Category, _ message: String) {
        logger(for: category).log("\(message, privacy: .public)")

        let line = "\(timestamp.string(from: .now)) [\(category.rawValue)] \(message)"
        file.append(line)
        recent.append(Entry(id: nextID, text: line))
        nextID += 1
        if recent.count > Self.recentLimit {
            recent.removeFirst(recent.count - Self.recentLimit)
        }
    }

    func clear() {
        recent.removeAll()
        file.clear()
        write(.app, "=== Log cleared · \(Self.environment) ===")
    }

    /// Writes the whole log to one temporary text file and returns its URL.
    func exportFile() async throws -> URL {
        let header = """
        TuneDash debug log
        Exported \(timestamp.string(from: .now)) (\(Self.utcOffset))
        \(Self.environment)
        """
        return try await file.export(header: header)
    }

    private func logger(for category: Category) -> Logger {
        if let logger = loggers[category] { return logger }
        let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "TuneDash", category: category.rawValue)
        loggers[category] = logger
        return logger
    }

    private static var environment: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        return "TuneDash \(version) (\(build)) · iOS \(os) · \(deviceModel) · \(utcOffset)"
    }

    /// `UTC+01:00`: enough to read the local timestamps. The time zone's name
    /// (`Europe/Berlin`) would also say roughly where the phone is.
    private static var utcOffset: String {
        let seconds = TimeZone.current.secondsFromGMT()
        let minutes = abs(seconds) / 60
        return String(format: "UTC%@%02d:%02d", seconds < 0 ? "-" : "+", minutes / 60, minutes % 60)
    }

    private static var deviceModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return "\(simulated) Simulator"
        }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

// MARK: - Formatting

extension DebugLog {
    /// `30 31 34 45 20`
    nonisolated static func hex(_ bytes: some Sequence<UInt8>) -> String {
        let digits = Array("0123456789ABCDEF".utf8)
        var out: [UInt8] = []
        for byte in bytes {
            if !out.isEmpty { out.append(0x20) }
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// `5 B  30 31 34 45 20  |014E |`: hex, then the printable characters.
    nonisolated static func dump(_ bytes: [UInt8]) -> String {
        let text = String(decoding: bytes.map { (0x20...0x7E).contains($0) ? $0 : 0x2E }, as: UTF8.self)
        return "\(bytes.count) B  \(hex(bytes))  |\(text)|"
    }

    nonisolated static func describe(_ error: Error) -> String {
        let error = error as NSError
        return "\(error.localizedDescription) (\(error.domain) \(error.code))"
    }
}

// MARK: - File

/// Appends lines to `Logs/tunedash.log` on a background queue.
nonisolated final class LogFile: @unchecked Sendable {
    private static let rotationSize: UInt64 = 4_000_000
    private static let exportPrefix = "TuneDash-log-"

    private let directory = URL.applicationSupportDirectory.appending(path: "Logs", directoryHint: .isDirectory)
    private var current: URL { directory.appending(path: "tunedash.log") }
    private var previous: URL { directory.appending(path: "tunedash.1.log") }

    private let queue = DispatchQueue(label: "TuneDash.LogFile", qos: .utility)
    // Only touched on `queue`.
    private var handle: FileHandle?
    private var size: UInt64 = 0

    func append(_ line: String) {
        let data = Data((line + "\n").utf8)
        queue.async { self.write(data) }
    }

    func clear() {
        queue.async {
            self.closeHandle()
            try? FileManager.default.removeItem(at: self.current)
            try? FileManager.default.removeItem(at: self.previous)
        }
    }

    /// Joins the older and the current file, after `header`, into one file in
    /// the temporary directory.
    func export(header: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try self.makeExport(header: header) })
            }
        }
    }

    private func write(_ data: Data) {
        do {
            if handle == nil { try open() }
            try handle?.write(contentsOf: data)
            size += UInt64(data.count)
            if size >= Self.rotationSize { rotate() }
        } catch {
            // Drop the line; the next one reopens the file.
            closeHandle()
        }
    }

    private func open() throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        if !manager.fileExists(atPath: current.path) {
            manager.createFile(atPath: current.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: current)
        size = try handle.seekToEnd()
        self.handle = handle
    }

    private func rotate() {
        closeHandle()
        try? FileManager.default.removeItem(at: previous)
        try? FileManager.default.moveItem(at: current, to: previous)
    }

    private func closeHandle() {
        try? handle?.close()
        handle = nil
        size = 0
    }

    private func makeExport(header: String) throws -> URL {
        let manager = FileManager.default
        let temporary = manager.temporaryDirectory
        // Remove earlier exports.
        for url in (try? manager.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? []
        where url.lastPathComponent.hasPrefix(Self.exportPrefix) {
            try? manager.removeItem(at: url)
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let url = temporary.appending(path: "\(Self.exportPrefix)\(formatter.string(from: .now)).txt")

        var data = Data((header + "\n\n").utf8)
        for source in [previous, current] {
            if let chunk = try? Data(contentsOf: source) { data.append(chunk) }
        }
        try data.write(to: url, options: .atomic)
        return url
    }
}

// MARK: - Sharing

/// The debug log as a shareable text file. The file is built when the user
/// picks a share target, so it holds everything logged up to that moment.
nonisolated struct DebugLogExport: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { _ in
            SentTransferredFile(try await DebugLog.shared.exportFile())
        }
    }
}
