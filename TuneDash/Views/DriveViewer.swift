import CoreLocation
import SwiftUI
import TuneProtocol
import TuneTrack

/// Plays back a recorded drive from the driver's seat: the map through the windscreen,
/// the Austin-Healey dash with the readings at the marker, the wheel turning as the car
/// turned, and a slider over the drive's time or distance at the bottom.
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
                ProgressView(recording.isDownloaded ? "Reading the drive…" : "Downloading from iCloud…")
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
            // Once read, the file is on this device, also when it came from iCloud.
            if case .loaded = load {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: recording.url, preview: SharePreview(recording.url.deletingPathExtension().lastPathComponent))
                }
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
            if timeline.samplesWithoutFix > 0 { line += ", \(timeline.samplesWithoutFix) reading(s) without a GPS fix" }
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
            "The file has no track points or readings with a time."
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

    /// Reads the file coordinated, so a recording that's only in iCloud so
    /// far is downloaded first. That waits for the download.
    nonisolated init(contentsOf url: URL) throws {
        var coordinationError: NSError?
        var track: Result<GPXTrack, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { url in
            track = Result { try GPX.read(contentsOf: url) }
        }
        if let coordinationError { throw coordinationError }
        guard let track else { throw CocoaError(.fileReadUnknown) }
        // Assigned rather than delegated, which Xcode previews can't compile.
        self = try LoadedDrive(track: track.get())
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

/// The windscreen, the dash and the slider for one loaded drive.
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
    @AppStorage(BodyColour.storageKey) private var bodyColour = BodyColour.standard
    @AppStorage("playback.axis") private var axis = Axis.time
    @AppStorage("playback.rate") private var rate = 10.0
    @AppStorage("playback.satellite") private var satellite = false

    /// Seconds since the drive's first point.
    @State private var elapsed: TimeInterval = 0
    @State private var isPlaying = false
    /// The driver's view through the windscreen, rather than a map to move by hand.
    @State private var following = true
    @State private var showAllRequest = 0

    private var timeline: TrackTimeline { drive.timeline }
    static let rates: [Double] = [1, 10, 60]

    var body: some View {
        let sample = timeline.sample(atElapsed: elapsed)
        GeometryReader { proxy in
            // Portrait shows the wheel down to its hub, the spokes going on into the dark of
            // the footwell, with the slider below; landscape has the slider over the lower
            // part of the wheel.
            let compact = proxy.size.width > proxy.size.height * 1.15
            let footroomSizes: CGFloat = compact ? 0 : 0.62
            let footroomPoints: CGFloat = compact ? 56 : 0
            let size = CockpitDash.size(
                width: proxy.size.width,
                height: compact ? proxy.size.height * 0.66 : proxy.size.height * 0.68 - 100,
                footroom: footroomPoints, footroomSizes: footroomSizes
            )
            VStack(spacing: 0) {
                windscreen(sample)
                CockpitDash(
                    readings: readings(sample),
                    maxRPM: maxRPM, redline: redline, dialName: dialName,
                    speedUnit: speedUnit, temperatureUnit: temperatureUnit, paint: bodyColour,
                    steering: SteeringWheel.angle(turnRate: timeline.turnRate(atElapsed: sample.elapsed), speed: sample.speed),
                    plate: timeline.hasIgnition ? nil : "NO IGNITION DATA",
                    size: size, footroom: footroomPoints + footroomSizes * size
                )
                .ignoresSafeArea(edges: .horizontal)
                .overlay(alignment: .bottom) {
                    if compact { controls(sample, compact: true) }
                }
                if !compact { controls(sample, compact: false) }
            }
        }
        .task(id: isPlaying) { await play() }
        .onDisappear { isPlaying = false }
    }

    /// The map through the glass, up under the navigation bar.
    private func windscreen(_ sample: TrackTimeline.Sample) -> some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if timeline.hasPosition {
                    DriveMap(
                        routes: drive.routes,
                        position: CLLocationCoordinate2D(latitude: sample.latitude, longitude: sample.longitude),
                        course: sample.course,
                        heading: (sample.speed ?? 0) > 1.5 ? sample.course : nil,
                        following: $following,
                        showAllRequest: showAllRequest,
                        satellite: satellite
                    )
                    .ignoresSafeArea(edges: [.top, .horizontal])
                } else {
                    NoFixWindscreen(hasIgnition: timeline.hasIgnition)
                }
            }
            .overlay(alignment: .top) {
                if timeline.hasPosition && !sample.hasFix { NoFixBadge() }
            }
            .overlay(alignment: .bottomTrailing) {
                if timeline.hasPosition { mapButtons }
            }
    }

    /// The slider and its buttons in the dark of the footwell, where the wheel fades out:
    /// below the dash, or in landscape over the lower part of the wheel.
    private func controls(_ sample: TrackTimeline.Sample, compact: Bool) -> some View {
        let fade: CGFloat = compact ? 40 : 18
        return scrubber(sample, compact: compact)
            .frame(maxWidth: compact ? 760 : 620)
            .padding(.horizontal)
            .padding(.top, compact ? 6 : 10)
            .padding(.bottom, compact ? 4 : 8)
            .frame(maxWidth: .infinity)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [Self.footwell.opacity(0), Self.footwell.opacity(compact ? 0.6 : 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: fade)
                    Self.footwell.opacity(compact ? 0.6 : 1)
                }
                .padding(.top, -fade)
                .ignoresSafeArea(edges: [.horizontal, .bottom])
                .allowsHitTesting(false)
            }
    }

    private static let footwell = Color(red: 0.025, green: 0.025, blue: 0.03)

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

    /// Two rows in portrait; one in landscape, where height is short.
    @ViewBuilder
    private func scrubber(_ sample: TrackTimeline.Sample, compact: Bool) -> some View {
        if compact {
            HStack(spacing: 12) {
                playButton(diameter: 38)
                slider(sample)
                position(sample)
                    .fixedSize()
                if timeline.hasPosition { axisPicker }
                rateButton
            }
        } else {
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    playButton(diameter: 44)
                    slider(sample)
                }
                HStack(alignment: .firstTextBaseline) {
                    position(sample)
                    Spacer(minLength: 8)
                    if timeline.hasPosition { axisPicker }
                    Spacer(minLength: 8)
                    rateButton
                }
            }
        }
    }

    private func playButton(diameter: CGFloat) -> some View {
        Button {
            isPlaying.toggle()
        } label: {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.body)
                .foregroundStyle(Vintage.ivory)
                .frame(width: diameter, height: diameter)
                .trimPlate(Circle(), lineWidth: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
    }

    private func slider(_ sample: TrackTimeline.Sample) -> some View {
        Slider(value: sliderValue(sample), in: 0...max(axisLength, 1)) { editing in
            if editing { isPlaying = false }
        }
        .accessibilityLabel(shownAxis == .time ? "Time" : "Distance")
        .accessibilityValue(positionText(sample))
    }

    private func position(_ sample: TrackTimeline.Sample) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(positionText(sample))
                .font(Vintage.font(.subheadline, size: 15))
                .foregroundStyle(Vintage.ivory)
            Text(sample.time.formatted(date: .omitted, time: .standard))
                .font(Vintage.font(.caption, size: 11))
                .foregroundStyle(Vintage.ivory.opacity(0.55))
        }
        .monospacedDigit()
    }

    private var axisPicker: some View {
        Picker("Slider", selection: $axis) {
            Text("Time").tag(Axis.time)
            Text("Distance").tag(Axis.distance)
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private var rateButton: some View {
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

    /// A drive without GPS has no distance to slide over.
    private var shownAxis: Axis { timeline.hasPosition ? axis : .time }

    private var axisLength: Double {
        shownAxis == .time ? timeline.duration : timeline.totalDistance
    }

    private func sliderValue(_ sample: TrackTimeline.Sample) -> Binding<Double> {
        Binding(
            get: { shownAxis == .time ? elapsed : sample.distance },
            set: { value in
                elapsed = shownAxis == .time ? value : timeline.elapsed(atDistance: value)
            }
        )
    }

    /// `12:34 of 1:02:13` or `5.2 of 34.0 km`, by the slider's axis.
    private func positionText(_ sample: TrackTimeline.Sample) -> String {
        switch shownAxis {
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

    /// The map or satellite imagery, and one button that switches between the driver's
    /// view and the whole route from above. It shows the view it switches to.
    private var mapButtons: some View {
        HStack(spacing: 10) {
            mapButton("globe.europe.africa.fill", label: "Satellite", isOn: satellite) {
                satellite.toggle()
            }
            Button {
                following.toggle()
                if !following { showAllRequest += 1 }
            } label: {
                Image(systemName: following ? "map" : "steeringwheel")
                    .font(.body)
                    .foregroundStyle(Vintage.ivory)
                    .frame(width: 40, height: 40)
                    .contentTransition(.symbolEffect(.replace))
                    .trimPlate(Circle(), lineWidth: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(following ? "Show whole drive" : "Show driver's view")
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
    }

    private func mapButton(_ symbol: String, label: String, isOn: Bool, perform: @escaping () -> Void) -> some View {
        Button {
            perform()
        } label: {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(isOn ? Vintage.amber : Vintage.ivory)
                .frame(width: 40, height: 40)
                .trimPlate(Circle(), lineWidth: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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
