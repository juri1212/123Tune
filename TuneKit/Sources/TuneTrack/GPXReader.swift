import Foundation
import TuneProtocol

/// A track read from a GPX file.
public struct GPXTrack: Equatable, Sendable {
    /// The file's or the first track's name.
    public var name: String?
    /// The track segments in file order. Segments without a usable point are left out.
    public var segments: [[TrackPoint]]
    /// The ignition's readings from moments without a GPS fix, in time order.
    public var samples: [IgnitionSample]
    /// True when the file ends early, for example a recording copied while it
    /// was still being written. The points before the break are kept.
    public var isTruncated = false

    public init(name: String? = nil, segments: [[TrackPoint]], samples: [IgnitionSample] = [], isTruncated: Bool = false) {
        self.name = name
        self.segments = segments
        self.samples = samples
        self.isTruncated = isTruncated
    }

    public var pointCount: Int { segments.reduce(0) { $0 + $1.count } }

    /// False for a recording made entirely without a GPS fix.
    public var hasPosition: Bool { pointCount > 0 }
}

public enum GPXReadError: Error, Equatable {
    /// The file has no track point with a position and a time, and no
    /// readings without a position either.
    case noTrackPoints
    /// The XML is broken before the first track point.
    case malformed(line: Int, reason: String)
}

extension GPX {
    /// Reads the tracks of a GPX 1.0 or 1.1 file, including TuneDash's
    /// ignition readings and the speed and course from Garmin's
    /// TrackPointExtension or GPX 1.0, and the readings TuneDash recorded
    /// without a fix.
    ///
    /// Every `trkseg` becomes a segment; several `trk` elements are read one
    /// after the other. Points without a time, or with a time before the
    /// previous point's, are left out, since playback needs a timeline.
    public static func read(_ data: Data) throws -> GPXTrack {
        let reader = GPXReader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        let complete = parser.parse()
        reader.closeSegment()
        guard reader.segments.contains(where: { !$0.isEmpty }) || !reader.samples.isEmpty else {
            if !complete {
                throw GPXReadError.malformed(
                    line: parser.lineNumber,
                    reason: parser.parserError?.localizedDescription ?? "Not a GPX file"
                )
            }
            throw GPXReadError.noTrackPoints
        }
        return GPXTrack(name: reader.name, segments: reader.segments, samples: reader.samples, isTruncated: !complete)
    }

    public static func read(contentsOf url: URL) throws -> GPXTrack {
        try read(Data(contentsOf: url, options: .mappedIfSafe))
    }

    /// Accepts `2026-12-01T06:55:12.345Z`, `2026-12-01T06:55:12Z` and UTC offsets such as `+01:00`.
    static func parseTime(_ text: String) -> Date? {
        if let date = try? Date(text, strategy: timeFormat) { return date }
        return try? Date(text, strategy: Date.ISO8601FormatStyle())
    }

    private static let timeFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}

/// Collects track points as `XMLParser` walks the file.
private final class GPXReader: NSObject, XMLParserDelegate {
    var name: String?
    var segments: [[TrackPoint]] = []
    var samples: [IgnitionSample] = []

    private var segment: [TrackPoint] = []
    private var lastTime: Date?
    /// Names of the open elements, outermost first.
    private var path: [String] = []
    private var text = ""

    // The point being read.
    private var inPoint = false
    private var latitude: Double?
    private var longitude: Double?
    private var elevation: Double?
    private var time: Date?
    private var speed: Double?
    private var course: Double?
    private var ignition: LiveData?
    private var gForce: [String: Double] = [:]

    // The reading without a position being read.
    private var inSample = false
    private var sampleTime: Date?

    func closeSegment() {
        if !segment.isEmpty { segments.append(segment) }
        segment = []
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String] = [:]
    ) {
        text = ""
        switch name {
        case "trkseg":
            closeSegment()
        case "sample" where namespaceURI == GPX.tuneNamespace && !inPoint:
            inSample = true
            sampleTime = attributes["time"].flatMap(GPX.parseTime)
            ignition = nil
        case "trkpt":
            inPoint = true
            latitude = attributes["lat"].flatMap(Double.init)
            longitude = attributes["lon"].flatMap(Double.init)
            elevation = nil
            time = nil
            speed = nil
            course = nil
            ignition = nil
            gForce = [:]
        default:
            break
        }
        path.append(name)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        path.removeLast()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""

        if inPoint {
            readPointElement(name, namespaceURI: namespaceURI, value: value)
        } else if inSample {
            if name == "sample", namespaceURI == GPX.tuneNamespace {
                inSample = false
                addSample()
            } else if namespaceURI == GPX.tuneNamespace {
                readIgnition(name, value)
            }
        } else if name == "trkseg" || name == "trk" {
            closeSegment()
        } else if name == "name", self.name == nil, !value.isEmpty, path.last == "metadata" || path.last == "trk" {
            self.name = value
        }
    }

    private func readPointElement(_ name: String, namespaceURI: String?, value: String) {
        if namespaceURI == GPX.tuneNamespace {
            if path.last == "gforce" {
                if let number = Double(value), number.isFinite { gForce[name] = number }
            } else {
                readIgnition(name, value)
            }
            return
        }
        switch name {
        case "trkpt":
            inPoint = false
            addPoint()
        case "ele" where path.last == "trkpt":
            elevation = Double(value)
        case "time" where path.last == "trkpt":
            time = GPX.parseTime(value)
        // GPX 1.0 has them in the point, Garmin's extension inside `extensions`.
        case "speed":
            speed = Double(value).flatMap { $0 >= 0 ? $0 : nil }
        case "course":
            course = Double(value).flatMap { $0 >= 0 ? $0 : nil }
        default:
            break
        }
    }

    private func readIgnition(_ name: String, _ value: String) {
        guard name != "ignition", let number = Double(value) else { return }
        var live = ignition ?? LiveData()
        switch name {
        case "rpm": live.rpm = number
        case "advance": live.advance = number
        case "map": live.manifoldPressure = number
        case "temp": live.temperature = number
        case "voltage": live.voltage = number
        case "coil": live.coilCurrent = number
        case "tuning": live.tuningMode = number != 0
        default: return
        }
        ignition = live
    }

    /// Keeps a reading without a position if it has a time and at least one value.
    private func addSample() {
        guard let sampleTime, let ignition else { return }
        if let last = samples.last?.time, sampleTime < last { return }
        samples.append(IgnitionSample(time: sampleTime, ignition: ignition))
    }

    private func addPoint() {
        guard let latitude, let longitude, let time,
              (-90...90).contains(latitude), (-180...180).contains(longitude)
        else { return }
        if let lastTime, time < lastTime { return }
        lastTime = time
        segment.append(TrackPoint(
            time: time, latitude: latitude, longitude: longitude,
            elevation: elevation, speed: speed, course: course, ignition: ignition,
            gForce: readGForce()
        ))
    }

    /// A point's `tune:gforce`, if it has both averages. A missing peak is
    /// taken to be the average.
    private func readGForce() -> GForce? {
        guard let lateral = gForce["lateral"], let longitudinal = gForce["longitudinal"] else { return nil }
        return GForce(
            lateral: lateral, longitudinal: longitudinal,
            lateralPeak: gForce["lateralPeak"] ?? lateral,
            longitudinalPeak: gForce["longitudinalPeak"] ?? longitudinal
        )
    }
}
