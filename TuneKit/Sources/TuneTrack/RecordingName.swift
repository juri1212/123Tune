import Foundation

/// The file names TuneDash gives its recordings, such as
/// `Drive 2026-12-01 07-55-12.gpx`, in local time. A demo recording, which
/// saves the sample drive rather than the car's, has ` (demo)` after the time:
/// `Drive 2026-12-01 07-55-12 (demo).gpx`. The name is what the recordings
/// list goes by, so it also works for a file that's still only in iCloud.
public enum RecordingName {
    public static let demoSuffix = " (demo)"

    /// `Drive 2026-12-01 07-55-12`, or with ` (demo)` added for a demo recording.
    public static func stem(startingAt date: Date, isDemo: Bool = false) -> String {
        "Drive \(formatter().string(from: date))" + (isDemo ? demoSuffix : "")
    }

    /// The start of a recording named by `stem`, such as
    /// `Drive 2026-12-01 07-55-12 2.gpx` or `Drive 2026-12-01 07-55-12 (demo).gpx`.
    public static func startDate(fromName name: String) -> Date? {
        guard name.hasPrefix("Drive "), name.count >= 25 else { return nil }
        let stamp = name.dropFirst(6).prefix(19)
        return formatter().date(from: String(stamp))
    }

    /// True for a demo recording's file name, with or without a number added.
    public static func isDemo(name: String) -> Bool {
        name.hasPrefix("Drive ") && (name as NSString).deletingPathExtension.contains(demoSuffix)
    }

    private static func formatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter
    }
}

extension TrackTimeline {
    /// The points of the first `played` seconds, moved in time so the first
    /// one is at `start`: what a demo recording saves of the sample drive. At
    /// least the first point, so even a very short demo recording has one.
    public func clip(played: TimeInterval, startingAt start: Date) -> [TrackPoint] {
        let count = max(1, elapsed.count { $0 <= played })
        let shift = start.timeIntervalSince(points[0].time)
        return points.prefix(count).map { point in
            var point = point
            point.time.addTimeInterval(shift)
            return point
        }
    }
}
