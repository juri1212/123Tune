import Foundation
import Testing
import TuneProtocol
@testable import TuneTrack

struct GPXTests {
    static let start = Date(timeIntervalSince1970: 1_796_108_112) // 2026-12-01T06:55:12Z

    static var cruising: LiveData {
        var live = LiveData()
        live.rpm = 2450
        live.advance = 24.4
        live.manifoldPressure = 65
        live.temperature = 41
        live.voltage = 13.875
        live.coilCurrent = 4.3937
        live.tuningMode = false
        return live
    }

    static func track(_ points: [TrackPoint], breakAfter: Int? = nil) -> String {
        var gpx = GPX.header(creator: "TuneDash 0.1 (7)", name: "Drive 1 Dec", source: "iPhone GPS, 123\\TUNE+ firmware 41-10-45", time: start)
        for (index, point) in points.enumerated() {
            gpx += GPX.point(point)
            if index == breakAfter { gpx += GPX.segmentBreak }
        }
        return gpx + GPX.footer
    }

    @Test func pointWithEverything() {
        let point = TrackPoint(
            time: Self.start.addingTimeInterval(1.25), latitude: 52.520008, longitude: 13.404954,
            elevation: 34.24, speed: 13.894, course: 271.04, ignition: Self.cruising
        )
        #expect(GPX.point(point) == """
              <trkpt lat="52.5200080" lon="13.4049540">
                <ele>34.2</ele>
                <time>2026-12-01T06:55:13.250Z</time>
                <extensions>
                  <gpxtpx:TrackPointExtension>
                    <gpxtpx:speed>13.89</gpxtpx:speed>
                    <gpxtpx:course>271.0</gpxtpx:course>
                  </gpxtpx:TrackPointExtension>
                  <tune:ignition>
                    <tune:rpm>2450</tune:rpm>
                    <tune:advance>24.4</tune:advance>
                    <tune:map>65</tune:map>
                    <tune:temp>41</tune:temp>
                    <tune:voltage>13.88</tune:voltage>
                    <tune:coil>4.39</tune:coil>
                    <tune:tuning>0</tune:tuning>
                  </tune:ignition>
                </extensions>
              </trkpt>

        """)
    }

    @Test func leavesOutWhatIsUnknown() {
        let bare = TrackPoint(time: Self.start, latitude: -33.8688, longitude: 151.2093)
        #expect(GPX.point(bare) == """
              <trkpt lat="-33.8688000" lon="151.2093000">
                <time>2026-12-01T06:55:12.000Z</time>
              </trkpt>

        """)

        // Only rpm has arrived so far: no empty elements for the rest.
        var live = LiveData()
        live.rpm = 900
        let idle = TrackPoint(time: Self.start, latitude: 1, longitude: 2, ignition: live)
        let text = GPX.point(idle)
        #expect(text.contains("<tune:rpm>900</tune:rpm>"))
        #expect(!text.contains("gpxtpx"))
        #expect(!text.contains("advance"))
    }

    @Test func negativeZeroIsWrittenAsZero() {
        #expect(GPX.format(-0.0001, 1) == "0.0")
        #expect(GPX.format(-0.4, 0) == "0")
        #expect(GPX.format(-12.5, 1) == "-12.5")
    }

    @Test func escapesText() {
        #expect(GPX.escape(#"Tom's <"fast"> & loud"#) == "Tom&apos;s &lt;&quot;fast&quot;&gt; &amp; loud")
        let header = GPX.header(creator: "A&B", name: "<drive>", source: nil, time: Self.start)
        #expect(header.contains(#"creator="A&amp;B""#))
        #expect(header.contains("<name>&lt;drive&gt;</name>"))
        #expect(!header.contains("<src>"))
    }

    /// The pieces together make one well-formed document, and a parser finds
    /// every point, both segments and the readings in their namespaces.
    @Test func wholeTrackParses() throws {
        let points = (0..<4).map { i in
            TrackPoint(
                time: Self.start.addingTimeInterval(Double(i)), latitude: 48.1 + Double(i) * 0.0001, longitude: 11.5,
                speed: 20, course: 90, ignition: i == 2 ? nil : Self.cruising
            )
        }
        let xml = Self.track(points, breakAfter: 1)
        let parsed = try ParsedGPX(xml)
        #expect(parsed.segments == 2)
        #expect(parsed.points == 4)
        #expect(parsed.values["\(GPX.tuneNamespace) rpm"] == ["2450", "2450", "2450"])
        #expect(parsed.values["\(GPX.trackPointExtensionNamespace) speed"]?.count == 4)
        #expect(parsed.values["\(GPX.namespace) src"] == [#"iPhone GPS, 123\TUNE+ firmware 41-10-45"#])
        #expect(GPX.isComplete(tail: Data(xml.utf8.suffix(16))))
    }

    @Test func recoversCutOffRecording() throws {
        let points = (0..<3).map { TrackPoint(time: Self.start.addingTimeInterval(Double($0)), latitude: 1, longitude: 2, ignition: Self.cruising) }
        let full = Self.track(points)
        let body = full.dropLast(GPX.footer.utf8.count)
        // Killed while writing the third point.
        let cut = Data(body.utf8.dropLast(40))
        #expect(!GPX.isComplete(tail: cut.suffix(16)))

        let keep = try #require(GPX.recovery(of: cut))
        #expect(keep.closing == GPX.footer)
        let recovered = String(decoding: cut.prefix(keep.length), as: UTF8.self) + keep.closing
        let parsed = try ParsedGPX(recovered)
        #expect(parsed.points == 2)

        // Killed right after a segment break: the empty segment is dropped.
        let afterBreak = Data((Self.track(points, breakAfter: 2).dropLast(GPX.footer.utf8.count)).utf8)
        let keepAfterBreak = try #require(GPX.recovery(of: afterBreak))
        #expect(try ParsedGPX(String(decoding: afterBreak.prefix(keepAfterBreak.length), as: UTF8.self) + keepAfterBreak.closing).points == 3)

        // Nothing but the header: nothing to recover.
        let headerOnly = GPX.header(creator: "TuneDash", name: "x", source: nil, time: Self.start)
        #expect(GPX.recovery(of: Data(headerOnly.utf8)) == nil)
    }

    static func sample(_ seconds: Double, rpm: Double = 2450) -> IgnitionSample {
        var live = cruising
        live.rpm = rpm
        return IgnitionSample(time: start.addingTimeInterval(seconds), ignition: live)
    }

    /// A drive as the recorder writes it when GPS drops out on the way: points,
    /// then readings without a position, then points again in a new segment.
    static func partialDrive(points before: Int, samples: Int, points after: Int) -> String {
        var gpx = GPX.header(creator: "TuneDash 0.1 (7)", name: "Tunnel", source: nil, time: start)
        var second = 0.0
        for _ in 0..<before {
            gpx += GPX.point(TrackPoint(time: start.addingTimeInterval(second), latitude: 48 + second * 0.0001, longitude: 11, ignition: cruising))
            second += 1
        }
        if samples > 0 {
            gpx += GPX.samplesStart
            for _ in 0..<samples {
                gpx += GPX.sample(sample(second))
                second += 1
            }
            gpx += GPX.samplesEnd
            if after > 0 { gpx += GPX.segmentBreak }
        }
        for _ in 0..<after {
            gpx += GPX.point(TrackPoint(time: start.addingTimeInterval(second), latitude: 48 + second * 0.0001, longitude: 11, ignition: cruising))
            second += 1
        }
        return gpx + GPX.footer
    }

    @Test func sampleWithoutPosition() {
        #expect(GPX.sample(Self.sample(2.5)) == """
                <tune:sample time="2026-12-01T06:55:14.500Z">
                  <tune:rpm>2450</tune:rpm>
                  <tune:advance>24.4</tune:advance>
                  <tune:map>65</tune:map>
                  <tune:temp>41</tune:temp>
                  <tune:voltage>13.88</tune:voltage>
                  <tune:coil>4.39</tune:coil>
                  <tune:tuning>0</tune:tuning>
                </tune:sample>

        """)
    }

    /// Without any fix, the file has an empty segment with the readings in its
    /// `extensions`, which is still well-formed GPX.
    @Test func driveWithoutPositionParses() throws {
        let parsed = try ParsedGPX(Self.partialDrive(points: 0, samples: 3, points: 0))
        #expect(parsed.points == 0)
        #expect(parsed.segments == 1)
        #expect(parsed.values["\(GPX.tuneNamespace) rpm"]?.count == 3)

        let tunnel = try ParsedGPX(Self.partialDrive(points: 2, samples: 3, points: 2))
        #expect(tunnel.points == 4)
        #expect(tunnel.segments == 2)
        #expect(tunnel.values["\(GPX.tuneNamespace) rpm"]?.count == 7)
    }

    @Test func recoversCutOffRecordingWithoutPosition() throws {
        let full = Self.partialDrive(points: 2, samples: 3, points: 0)
        // Killed while writing the third sample, inside the segment's `extensions`.
        let body = full.dropLast((GPX.samplesEnd + GPX.footer).utf8.count)
        let cut = Data(body.utf8.dropLast(30))
        let keep = try #require(GPX.recovery(of: cut))
        #expect(keep.closing == GPX.samplesEnd + GPX.footer)
        let recovered = try ParsedGPX(String(decoding: cut.prefix(keep.length), as: UTF8.self) + keep.closing)
        #expect(recovered.points == 2)
        #expect(recovered.values["\(GPX.tuneNamespace) rpm"]?.count == 4)

        // Killed right after the fix came back: the samples' `extensions` is
        // closed and the new segment opened, but no point written yet.
        let back = Self.partialDrive(points: 2, samples: 3, points: 1)
        let point = GPX.point(TrackPoint(time: Self.start.addingTimeInterval(5), latitude: 48.0005, longitude: 11, ignition: Self.cruising))
        let beforePoint = Data(back.dropLast((point + GPX.footer).utf8.count).utf8)
        let keepBack = try #require(GPX.recovery(of: beforePoint))
        #expect(keepBack.closing == GPX.samplesEnd + GPX.footer)
        #expect(try ParsedGPX(String(decoding: beforePoint.prefix(keepBack.length), as: UTF8.self) + keepBack.closing).points == 2)
    }
}

/// Counts elements with XMLParser, which also checks that the XML is well formed.
private final class ParsedGPX: NSObject, XMLParserDelegate {
    var points = 0
    var segments = 0
    /// Text of each leaf element, keyed by "namespace localName".
    var values: [String: [String]] = [:]
    private var text = ""

    init(_ xml: String) throws {
        super.init()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.shouldProcessNamespaces = true
        parser.delegate = self
        guard parser.parse() else {
            throw parser.parserError ?? CocoaError(.coderReadCorrupt)
        }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        if name == "trkpt" { points += 1 }
        if name == "trkseg" { segments += 1 }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { values["\(namespaceURI ?? "") \(name)", default: []].append(value) }
        text = ""
    }
}
