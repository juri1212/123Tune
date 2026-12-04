import CoreLocation
import SwiftUI
import TuneProtocol
import TuneTrack

/// Plays back a recorded drive: the route on a map with a marker, the Austin-Healey
/// dashboard with the readings at the marker, and a slider over the drive's time or
/// distance at the bottom.
struct DriveViewer: View {
    let recording: Recording

    private enum Load {
        case loading
        case loaded(LoadedDrive)
        case failed(String)
    }

    @State private var load = Load.loading

    var body: some View {
        Group {
            switch load {
            case .loading:
                ProgressView("Reading the drive…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let drive):
                DrivePlayback(drive: drive)
            case .failed(let reason):
                ContentUnavailableView("Can't show this drive", systemImage: "exclamationmark.triangle", description: Text(reason))
            }
        }
        .navigationTitle(recording.startedAt.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: recording.url, preview: SharePreview(recording.url.deletingPathExtension().lastPathComponent))
            }
        }
        .task(id: recording.url) { await read() }
    }

    private func read() async {
        let url = recording.url
        let result = await Task.detached(priority: .userInitiated) {
            Result { try LoadedDrive(contentsOf: url) }
        }.value
        let name = url.lastPathComponent
        switch result {
        case .success(let drive):
            let timeline = drive.timeline
            var line = "Opened \(name): \(timeline.points.count) points in \(timeline.segmentCount) segment(s), "
                + "\(Int(timeline.duration)) s, \(Int(timeline.totalDistance)) m"
            line += timeline.hasIgnition ? ", with ignition data" : ", without ignition data"
            if drive.isTruncated { line += ". The file ends early" }
            DebugLog.log(.recording, line)
            load = .loaded(drive)
        case .failure(let error):
            DebugLog.log(.recording, "Couldn't open \(name): \(DebugLog.describe(error))")
            load = .failed(Self.describe(error))
        }
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case GPXReadError.noTrackPoints:
            "The file has no track points with a time."
        case GPXReadError.malformed(let line, _):
            "The file isn't a GPX file, or it's damaged at line \(line)."
        default:
            error.localizedDescription
        }
    }
}

/// A recording read and laid out for playback.
struct LoadedDrive: Sendable {
    let timeline: TrackTimeline
    /// One line per track segment, for the map.
    let routes: [[CLLocationCoordinate2D]]
    let isTruncated: Bool

    nonisolated init(contentsOf url: URL) throws {
        let track = try GPX.read(contentsOf: url)
        try self.init(track: track)
    }

    nonisolated init(track: GPXTrack) throws {
        guard let timeline = TrackTimeline(track) else { throw GPXReadError.noTrackPoints }
        self.timeline = timeline
        isTruncated = track.isTruncated
        routes = track.segments.map { segment in
            segment.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        }
    }
}

/// The map, the dashboard and the slider for one loaded drive.
private struct DrivePlayback: View {
    let drive: LoadedDrive

    /// What the slider runs over.
    enum Axis: String, CaseIterable, Identifiable {
        case time, distance
        var id: Self { self }
    }

    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
    @AppStorage("gauge.dialName") private var dialName = RevCounterGauge.defaultDialName
    @AppStorage(TemperatureUnit.storageKey) private var temperatureUnit = TemperatureUnit.localDefault
    @AppStorage(SpeedUnit.storageKey) private var speedUnit = SpeedUnit.localDefault
    @AppStorage("playback.axis") private var axis = Axis.time
    @AppStorage("playback.rate") private var rate = 10.0

    /// Seconds since the drive's first point.
    @State private var elapsed: TimeInterval = 0
    @State private var isPlaying = false
    @State private var following = false
    @State private var showAllRequest = 0

    private var timeline: TrackTimeline { drive.timeline }
    static let rates: [Double] = [1, 10, 60]

    var body: some View {
        let sample = timeline.sample(atElapsed: elapsed)
        GeometryReader { proxy in
            if proxy.size.width > proxy.size.height * 1.15 {
                // Landscape: the dashboard and the slider beside the map.
                HStack(spacing: 0) {
                    map(sample)
                    controls(sample)
                        .frame(width: min(460, proxy.size.width * 0.5))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .background(background)
                }
            } else {
                VStack(spacing: 0) {
                    map(sample)
                    controls(sample)
                        .frame(maxWidth: .infinity)
                        .background(background)
                }
            }
        }
        .task(id: isPlaying) { await play() }
        .onDisappear { isPlaying = false }
    }

    private func map(_ sample: TrackTimeline.Sample) -> some View {
        DriveMap(
            routes: drive.routes,
            position: CLLocationCoordinate2D(latitude: sample.latitude, longitude: sample.longitude),
            course: sample.course,
            following: $following,
            showAllRequest: showAllRequest
        )
        .ignoresSafeArea(edges: [.horizontal, .bottom])
        .overlay(alignment: .bottomTrailing) { mapButtons }
    }

    /// The dashboard, directly above the slider.
    private func controls(_ sample: TrackTimeline.Sample) -> some View {
        VStack(spacing: 12) {
            HealeyDashboard(
                readings: readings(sample),
                maxRPM: maxRPM, redline: redline, dialName: dialName,
                speedUnit: speedUnit, temperatureUnit: temperatureUnit,
                plate: timeline.hasIgnition ? nil : "NO IGNITION DATA"
            )
            scrubber(sample)
        }
        .frame(maxWidth: 620)
        .padding(.horizontal)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private func readings(_ sample: TrackTimeline.Sample) -> DashReadings {
        let live = sample.ignition
        return DashReadings(
            rpm: live?.rpm,
            peakRPM: sample.peakRPM,
            speed: sample.speed,
            voltage: live?.voltage,
            temperature: live?.temperature,
            advance: live?.advance,
            trip: sample.distance,
            odometer: timeline.totalDistance,
            ignitionLamp: live != nil && (live?.rpm ?? 0) < 50
        )
    }

    // MARK: - Slider

    private func scrubber(_ sample: TrackTimeline.Sample) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                Button {
                    isPlaying.toggle()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.body)
                        .foregroundStyle(Vintage.ivory)
                        .frame(width: 44, height: 44)
                        .trimPlate(Circle(), lineWidth: 2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")

                Slider(value: sliderValue(sample), in: 0...max(axisLength, 1)) { editing in
                    if editing { isPlaying = false }
                }
                .accessibilityLabel(axis == .time ? "Time" : "Distance")
                .accessibilityValue(positionText(sample))
            }

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(positionText(sample))
                        .font(Vintage.font(.subheadline, size: 15))
                        .foregroundStyle(Vintage.ivory)
                    Text(sample.time.formatted(date: .omitted, time: .standard))
                        .font(Vintage.font(.caption, size: 11))
                        .foregroundStyle(Vintage.ivory.opacity(0.55))
                }
                .monospacedDigit()
                Spacer(minLength: 8)
                Picker("Slider", selection: $axis) {
                    Text("Time").tag(Axis.time)
                    Text("Distance").tag(Axis.distance)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Spacer(minLength: 8)
                Button {
                    rate = Self.rates.first { $0 > rate } ?? Self.rates[0]
                } label: {
                    Text("\(Int(rate))×")
                        .font(Vintage.font(.subheadline, size: 14))
                        .monospacedDigit()
                        .foregroundStyle(Vintage.ivory)
                        .frame(minWidth: 44, minHeight: 30)
                        .trimPlate(Capsule(), lineWidth: 1.5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Playback speed")
                .accessibilityValue("\(Int(rate)) times")
            }
        }
    }

    private var axisLength: Double {
        axis == .time ? timeline.duration : timeline.totalDistance
    }

    private func sliderValue(_ sample: TrackTimeline.Sample) -> Binding<Double> {
        Binding(
            get: { axis == .time ? elapsed : sample.distance },
            set: { value in
                elapsed = axis == .time ? value : timeline.elapsed(atDistance: value)
            }
        )
    }

    /// `12:34 of 1:02:13` or `5.2 of 34.0 km`, by the slider's axis.
    private func positionText(_ sample: TrackTimeline.Sample) -> String {
        switch axis {
        case .time:
            "\(Self.clock(sample.elapsed, total: timeline.duration)) of \(Self.clock(timeline.duration, total: timeline.duration))"
        case .distance:
            "\(speedUnit.figure(meters: sample.distance)) of \(speedUnit.distance(meters: timeline.totalDistance))"
        }
    }

    private static func clock(_ seconds: TimeInterval, total: TimeInterval) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: total >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    // MARK: - Playback

    /// Runs while playing: moves on `rate` seconds of the drive per second, jumping over
    /// the gaps between segments, and stops at the end.
    private func play() async {
        guard isPlaying else { return }
        if elapsed >= timeline.duration { elapsed = 0 }
        var last = ContinuousClock.now
        while isPlaying, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
            let now = ContinuousClock.now
            let step = (now - last) / .seconds(1)
            last = now
            elapsed = min(timeline.duration, timeline.skippingGap(elapsed + step * rate))
            if elapsed >= timeline.duration { isPlaying = false }
        }
    }

    // MARK: - Map

    private var mapButtons: some View {
        VStack(spacing: 10) {
            mapButton(following ? "location.fill" : "location", label: following ? "Stop following" : "Follow position") {
                following.toggle()
            }
            mapButton("arrow.up.left.and.arrow.down.right", label: "Show whole drive") {
                following = false
                showAllRequest += 1
            }
        }
        .padding(12)
    }

    private func mapButton(_ symbol: String, label: String, perform: @escaping () -> Void) -> some View {
        Button {
            perform()
        } label: {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(Vintage.ivory)
                .frame(width: 40, height: 40)
                .trimPlate(Circle(), lineWidth: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var background: some View {
        LinearGradient(
            colors: [Color(red: 0.09, green: 0.09, blue: 0.11), Color(red: 0.02, green: 0.02, blue: 0.03)],
            startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

#Preview("Playback") {
    // Ten minutes round a small loop, with the ignition's readings.
    let start = Date(timeIntervalSince1970: 1_796_108_112)
    let points = (0..<600).map { i -> TrackPoint in
        let angle = Double(i) / 600 * 2 * .pi
        var live = LiveData()
        live.rpm = 1800 + 1200 * sin(angle * 3)
        live.advance = 22 + 8 * sin(angle * 3)
        live.temperature = 30 + Double(i) / 20
        live.voltage = 14.1
        return TrackPoint(
            time: start.addingTimeInterval(Double(i)),
            latitude: 48.1374 + 0.01 * sin(angle), longitude: 11.5755 + 0.015 * cos(angle),
            speed: 18 + 8 * sin(angle * 3), ignition: live
        )
    }
    NavigationStack {
        DrivePlayback(drive: try! LoadedDrive(track: GPXTrack(segments: [points])))
            .navigationTitle("Drive")
            .navigationBarTitleDisplayMode(.inline)
    }
    .preferredColorScheme(.dark)
}
