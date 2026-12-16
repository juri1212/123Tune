import Foundation
import TuneProtocol

/// One GPX track point: a GPS fix and the ignition's readings at that moment.
public struct TrackPoint: Equatable, Sendable {
    public var time: Date
    public var latitude: Double
    public var longitude: Double
    /// Meters above mean sea level.
    public var elevation: Double?
    /// Meters per second.
    public var speed: Double?
    /// Direction of travel, degrees clockwise from true north.
    public var course: Double?
    /// The ignition's latest readings, or nil when no live data was arriving.
    public var ignition: LiveData?
    /// The car's acceleration since the previous point, from the iPhone's
    /// motion sensors. Nil before the recorder has learned which way the
    /// car's forward is, and in recordings without them.
    public var gForce: GForce?

    public init(
        time: Date, latitude: Double, longitude: Double,
        elevation: Double? = nil, speed: Double? = nil, course: Double? = nil,
        ignition: LiveData? = nil, gForce: GForce? = nil
    ) {
        self.time = time
        self.latitude = latitude
        self.longitude = longitude
        self.elevation = elevation
        self.speed = speed
        self.course = course
        self.ignition = ignition
        self.gForce = gForce
    }
}

/// The ignition's readings at a moment without a usable GPS fix, such as in a
/// garage or a tunnel. A GPX track point needs a position, so these are kept
/// apart from the track.
public struct IgnitionSample: Equatable, Sendable {
    public var time: Date
    public var ignition: LiveData

    public init(time: Date, ignition: LiveData) {
        self.time = time
        self.ignition = ignition
    }
}

/// Writes a GPX 1.1 track in pieces, so a recording can stream to a file:
/// `header`, then `point` for each fix (`segmentBreak` after a gap in the
/// fixes), then `footer`.
///
/// While there's no fix, the ignition's readings are written without a
/// position: `samplesStart`, then `sample` for each, then `samplesEnd` and
/// `segmentBreak` once fixes come back. They sit in the segment's own
/// `extensions`, after its last point, which GPX 1.1 allows; other tools see a
/// break in the track.
///
/// Speed and course go in Garmin's TrackPointExtension v2, which most GPX
/// tools read. The ignition's readings go in TuneDash's own namespace, which
/// `docs/gpx.md` describes.
public enum GPX {
    public static let namespace = "http://www.topografix.com/GPX/1/1"
    public static let trackPointExtensionNamespace = "http://www.garmin.com/xmlschemas/TrackPointExtension/v2"
    public static let tuneNamespace = "https://github.com/juri1212/123Tune/blob/main/docs/gpx.md"
    /// The track `type` of a demo recording: the sample drive, not the car's.
    public static let demoType = "demo"

    /// The XML declaration, the `gpx` element, metadata and the opening of
    /// the track and its first segment.
    ///
    /// - Parameters:
    ///   - creator: the app and its version, such as `TuneDash 0.1 (12)`.
    ///   - name: the recording's name, used for the file and the track.
    ///   - source: where the data comes from, for the track's `src`.
    ///   - type: the track's `type`, such as `demo` for the sample drive a
    ///     demo recording saves (`demoType`).
    public static func header(creator: String, name: String, source: String?, type: String? = nil, time: Date) -> String {
        var lines = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<gpx version="1.1" creator="\#(escape(creator))""#
                + #" xmlns="\#(namespace)""#
                + #" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance""#
                + #" xmlns:gpxtpx="\#(trackPointExtensionNamespace)""#
                + #" xmlns:tune="\#(tuneNamespace)""#
                + #" xsi:schemaLocation="\#(namespace) http://www.topografix.com/GPX/1/1/gpx.xsd"#
                + #" \#(trackPointExtensionNamespace) https://www8.garmin.com/xmlschemas/TrackPointExtensionv2.xsd">"#,
            "  <metadata>",
            "    <name>\(escape(name))</name>",
            "    <time>\(timestamp(time))</time>",
            "  </metadata>",
            "  <trk>",
            "    <name>\(escape(name))</name>",
        ]
        if let source { lines.append("    <src>\(escape(source))</src>") }
        if let type { lines.append("    <type>\(escape(type))</type>") }
        lines.append("    <trkseg>")
        return lines.joined(separator: "\n") + "\n"
    }

    /// One `trkpt` element, on several lines, ending with a newline.
    public static func point(_ point: TrackPoint) -> String {
        var lines = [#"      <trkpt lat="\#(format(point.latitude, 7))" lon="\#(format(point.longitude, 7))">"#]
        if let elevation = point.elevation { lines.append("        <ele>\(format(elevation, 1))</ele>") }
        lines.append("        <time>\(timestamp(point.time))</time>")

        var motion: [String] = []
        if let speed = point.speed { motion.append("<gpxtpx:speed>\(format(speed, 2))</gpxtpx:speed>") }
        if let course = point.course { motion.append("<gpxtpx:course>\(format(course, 1))</gpxtpx:course>") }

        let readings = point.ignition.map(ignitionElements) ?? []
        let gForce = point.gForce.map(gForceElements) ?? []
        if !motion.isEmpty || !readings.isEmpty || !gForce.isEmpty {
            lines.append("        <extensions>")
            if !motion.isEmpty {
                lines.append("          <gpxtpx:TrackPointExtension>")
                lines += motion.map { "            " + $0 }
                lines.append("          </gpxtpx:TrackPointExtension>")
            }
            if !readings.isEmpty {
                lines.append("          <tune:ignition>")
                lines += readings.map { "            " + $0 }
                lines.append("          </tune:ignition>")
            }
            if !gForce.isEmpty {
                lines.append("          <tune:gforce>")
                lines += gForce.map { "            " + $0 }
                lines.append("          </tune:gforce>")
            }
            lines.append("        </extensions>")
        }
        lines.append("      </trkpt>")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Closes the current segment and opens a new one, for a gap in the fixes.
    public static let segmentBreak = "    </trkseg>\n    <trkseg>\n"

    public static let footer = "    </trkseg>\n  </trk>\n</gpx>\n"

    // MARK: - Readings without a fix

    /// Opens the segment's `extensions`, for readings without a position.
    public static let samplesStart = "      <extensions>\n"

    /// Closes the segment's `extensions`. Comes before `segmentBreak` or `footer`.
    public static let samplesEnd = "      </extensions>\n"

    /// One `tune:sample` element: the ignition's readings at a moment without a fix.
    public static func sample(_ sample: IgnitionSample) -> String {
        var lines = [#"        <tune:sample time="\#(timestamp(sample.time))">"#]
        lines += ignitionElements(sample.ignition).map { "          " + $0 }
        lines.append("        </tune:sample>")
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Interrupted recordings

    /// True if `tail`, the end of a file, holds the closing `</gpx>` tag.
    public static func isComplete(tail: Data) -> Bool {
        tail.range(of: Data("</gpx>".utf8)) != nil
    }

    /// For a recording cut off before its footer, for example because the
    /// app was killed: how many bytes to keep, and what to append to close the
    /// file. That keeps everything up to the last complete track point or
    /// sample, so one that was only partly written is dropped. Nil if there's
    /// neither.
    public static func recovery(of data: Data) -> (length: Int, closing: String)? {
        let point = data.range(of: Data(pointEnd.utf8), options: .backwards)?.upperBound
        let sample = data.range(of: Data(sampleEnd.utf8), options: .backwards)?.upperBound
        if let sample, sample > point ?? 0 {
            // Samples are always inside the segment's `extensions`.
            return (sample, samplesEnd + footer)
        }
        return point.map { ($0, footer) }
    }

    private static let pointEnd = "</trkpt>\n"
    private static let sampleEnd = "</tune:sample>\n"

    // MARK: - Formatting

    /// `rpm`, `advance` … for the readings the ignition has sent so far.
    private static func ignitionElements(_ live: LiveData) -> [String] {
        func element(_ name: String, _ value: Double?, _ decimals: Int) -> String? {
            value.map { "<tune:\(name)>\(format($0, decimals))</tune:\(name)>" }
        }
        return [
            element("rpm", live.rpm, 0),
            element("advance", live.advance, 1),
            element("map", live.manifoldPressure, 0),
            element("temp", live.temperature, 0),
            element("voltage", live.voltage, 2),
            element("coil", live.coilCurrent, 2),
            live.tuningMode.map { "<tune:tuning>\($0 ? 1 : 0)</tune:tuning>" },
        ].compactMap { $0 }
    }

    /// `lateral`, `longitudinal` and their peaks, to 0.01 g.
    private static func gForceElements(_ g: GForce) -> [String] {
        [
            ("lateral", g.lateral), ("longitudinal", g.longitudinal),
            ("lateralPeak", g.lateralPeak), ("longitudinalPeak", g.longitudinalPeak),
        ].map { "<tune:\($0)>\(format($1, 2))</tune:\($0)>" }
    }

    /// Fixed decimals with a period, whatever the locale.
    static func format(_ value: Double, _ decimals: Int) -> String {
        let text = String(format: "%.\(decimals)f", value)
        // "-0.0" reads oddly in a track.
        return text.hasPrefix("-") && text.allSatisfy({ "-0.".contains($0) }) ? String(text.dropFirst()) : text
    }

    /// UTC with milliseconds: `2026-12-01T06:55:12.345Z`.
    static func timestamp(_ date: Date) -> String {
        date.formatted(timeFormat)
    }

    private static let timeFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(character)
            }
        }
        return out
    }
}
