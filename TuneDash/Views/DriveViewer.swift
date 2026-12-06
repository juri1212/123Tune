import CoreLocation
import SwiftUI
import TuneProtocol
import TuneTrack

/// Plays back a recorded drive from the driver's seat: the map through the windscreen,
/// the Austin-Healey dash with the readings at the marker, the wheel turning as the car
/// turned, and a slider over the drive's time or distance at the bottom. A swipe across the
/// dash turns it to the same moment as plain numbers, charts and a summary.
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
    /// Summary and plotted series for the data page.
    let stats: DriveStats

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
        stats = DriveStats(timeline)
        isTruncated = track.isTruncated
        routes = track.segments.map { segment in
            segment.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        }
    }
}

/// What the replay slider runs over.
enum PlaybackAxis: String, CaseIterable, Identifiable {
    case time, distance
    var id: Self { self }
}

/// The two pages of the replay's dash.
enum PlaybackPage: String, CaseIterable, Identifiable {
    /// The retro view from the driver's seat.
    case cockpit
    /// Plain numbers, charts and the summary.
    case data
    var id: Self { self }
}

/// How much of the map the data page leaves, for those who only want the numbers. The
/// cockpit always has the whole map.
enum PlaybackMapSize: String, CaseIterable {
    case full, third, hidden

    /// The map's height out of `full` points.
    func height(of full: CGFloat) -> CGFloat {
        switch self {
        case .full: full
        case .third: full / 3
        case .hidden: 0
        }
    }

    var name: String {
        switch self {
        case .full: "Full map"
        case .third: "Small map"
        case .hidden: "No map"
        }
    }
}

/// A replay: the map, the dash, which turns over to the data, and one shared slider: the
/// position, play state and axis carry over when turning the dash.
private struct DrivePlayback: View {
    let drive: LoadedDrive

    typealias Axis = PlaybackAxis

    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
    @AppStorage("gauge.dialName") private var dialName = RevCounterGauge.defaultDialName
    @AppStorage(TemperatureUnit.storageKey) private var temperatureUnit = TemperatureUnit.localDefault
    @AppStorage(SpeedUnit.storageKey) private var speedUnit = SpeedUnit.localDefault
    @AppStorage(BodyColour.storageKey) private var bodyColour = BodyColour.standard
    @AppStorage("playback.axis") private var axis = Axis.time
    @AppStorage("playback.rate") private var rate = 10.0
    @AppStorage("playback.satellite") private var satellite = false
    @AppStorage("playback.page") private var page = PlaybackPage.cockpit
    @AppStorage("playback.dataMap") private var dataMap = PlaybackMapSize.full

    /// Seconds since the drive's first point.
    @State private var elapsed: TimeInterval = 0
    @State private var isPlaying = false
    /// The driver's view through the windscreen, rather than a map to move by hand.
    @State private var following = true
    @State private var showAllRequest = 0
    /// Where the dash's pager is on screen, for laying out its pages.
    @State private var pagerFrame = CGRect.zero
    /// Points the data page's handle is dragged up, while dragging.
    @State private var lift: CGFloat = 0
    /// Height of the controls below the map and the dash.
    @State private var controlsHeight: CGFloat = 0

    private var timeline: TrackTimeline { drive.timeline }
    static let rates: [Double] = [1, 10, 60]

    var body: some View {
        let sample = timeline.sample(atElapsed: elapsed)
        GeometryReader { proxy in
            // Portrait: the map above the dash, the wheel down to its hub, the controls below.
            // Landscape: the map beside the dash, so it keeps a fair share of the short
            // screen, and the controls in one row below both, clear of the wheel.
            let landscape = proxy.size.width > proxy.size.height * 1.15
            let room = landscape ? landscapeRoom(proxy) : portraitRoom(proxy)
            let stack = landscape ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            VStack(spacing: 0) {
                stack {
                    windscreen(sample, showsButtons: room.map >= (landscape ? 120 : 70))
                        // Out of sight also under the navigation bar, where it runs on.
                        .opacity(room.map < 1 ? 0 : 1)
                        .frame(width: landscape ? room.map : nil)
                    pager(sample, proxy: proxy, room: room, landscape: landscape)
                }
                // Side by side, the map and the dash share the whole width, corners and all.
                .ignoresSafeArea(edges: landscape ? .horizontal : [])
                controls(sample, compact: landscape)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controlsHeight = $0 }
            }
            .animation(.snappy, value: page)
        }
        .task(id: isPlaying) { await play() }
        .onDisappear { isPlaying = false }
    }

    /// How the screen is shared between the map and the dash.
    private struct Room {
        /// Diameter of the large instruments.
        var size: CGFloat
        /// Points of dash below the instruments.
        var footroom: CGFloat
        /// The map's height in portrait or width in landscape: with the cockpit, and now.
        var fullMap: CGFloat
        var restingMap: CGFloat
        var map: CGFloat
    }

    /// The data page can be pulled over the map, to a third of it or all of it; the cockpit
    /// always has the whole map.
    private func room(size: CGFloat, footroom: CGFloat, fullMap: CGFloat) -> Room {
        let restingMap = page == .data ? dataMap.height(of: fullMap) : fullMap
        let map = page == .data ? min(fullMap, max(0, restingMap - lift)) : fullMap
        return Room(size: size, footroom: footroom, fullMap: fullMap, restingMap: restingMap, map: map)
    }

    private func portraitRoom(_ proxy: GeometryProxy) -> Room {
        let footroomSizes: CGFloat = 0.62
        let size = CockpitDash.size(
            width: proxy.size.width, height: proxy.size.height * 0.68 - 100, footroomSizes: footroomSizes
        )
        let footroom = footroomSizes * size
        let dashHeight = CockpitDash.height(size: size, footroom: footroom)
        return room(size: size, footroom: footroom, fullMap: max(0, proxy.size.height - dashHeight - controlsHeight))
    }

    private func landscapeRoom(_ proxy: GeometryProxy) -> Room {
        let height = max(0, proxy.size.height - controlsHeight)
        // The dash runs out under the trailing corner, where it keeps its instruments
        // clear of the screen's edge: it's centred, so that costs it the inset on each side.
        let inset = proxy.safeAreaInsets.trailing
        let target = CockpitDash.size(width: 10_000, height: height, footroomSizes: 0.62)
        var needed = target * 3.8 + 16
        while needed < proxy.size.width, CockpitDash.size(width: needed, height: height, footroomSizes: 0.62) < target - 0.5 {
            needed += 8
        }
        // Widths across the whole screen, safe areas included.
        let width = proxy.size.width + proxy.safeAreaInsets.leading + inset
        let dashWidth = min(max(needed + 2 * inset, width * 0.45), width * 0.62)
        let size = CockpitDash.size(width: dashWidth - 2 * inset, height: height, footroomSizes: 0.62)
        // The wheel goes on to the controls.
        let footroom = max(0, height - CockpitDash.height(size: size, footroom: 0))
        return room(size: size, footroom: footroom, fullMap: width - dashWidth)
    }

    /// The dash, which turns over to the numbers; the map and the slider stay put.
    private func pager(_ sample: TrackTimeline.Sample, proxy: GeometryProxy, room: Room, landscape: Bool) -> some View {
        // Out under the corners the pager's pages shift by half the difference.
        let trailing = proxy.safeAreaInsets.trailing
        let leading = !landscape || room.map < 1 ? proxy.safeAreaInsets.leading : 0
        let shift = (trailing - leading) / 2
        return TabView(selection: $page) {
            PagerPage(pager: pagerFrame, shift: shift) {
                CockpitDash(
                    readings: readings(sample),
                    maxRPM: maxRPM, redline: redline, dialName: dialName,
                    speedUnit: speedUnit, temperatureUnit: temperatureUnit, paint: bodyColour,
                    steering: SteeringWheel.angle(turnRate: timeline.turnRate(atElapsed: sample.elapsed), speed: sample.speed),
                    plate: timeline.hasIgnition ? nil : "NO IGNITION DATA",
                    size: room.size, footroom: room.footroom
                )
            }
            .tag(PlaybackPage.cockpit)

            PagerPage(pager: pagerFrame, shift: shift) {
                DriveDataView(
                    drive: drive, sample: sample, axis: shownAxis,
                    speedUnit: speedUnit, temperatureUnit: temperatureUnit, redline: redline,
                    wide: landscape && pagerFrame.width > 680,
                    // Clear of the screen's corners and the map's handle.
                    insets: EdgeInsets(
                        top: landscape ? 0 : 14,
                        leading: landscape && room.map >= 1 ? 14 : proxy.safeAreaInsets.leading,
                        bottom: 0,
                        trailing: proxy.safeAreaInsets.trailing
                    )
                ) { seconds in
                    isPlaying = false
                    elapsed = seconds
                }
            }
            .tag(PlaybackPage.data)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        // In landscape it takes what the map leaves, out under the trailing corner.
        .frame(height: landscape ? nil : CockpitDash.height(size: room.size, footroom: room.footroom) + room.fullMap - room.map)
        .frame(maxWidth: .infinity)
        .overlay(alignment: landscape ? .leading : .top) {
            if page == .data {
                mapHandle(room: room, landscape: landscape)
                    // Clear of the screen's corner with the map hidden.
                    .padding(.leading, landscape && room.map < 1 ? max(0, proxy.safeAreaInsets.leading - 22) : 0)
            }
        }
        // The dash runs out to the screen's edges.
        .ignoresSafeArea(edges: .horizontal)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pagerFrame = $0 }
    }

    /// Two dots, as on the Home Screen, for the dash's two pages; a swipe across the dash
    /// turns them. Over the slider in portrait and under it in landscape, clear of the
    /// wheel's hub.
    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(PlaybackPage.allCases) { target in
                Circle()
                    .fill(Vintage.ivory.opacity(page == target ? 0.95 : 0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: page)
        .accessibilityElement()
        .accessibilityLabel("Dash")
        .accessibilityValue(page == .cockpit ? "Cockpit, page 1 of 2" : "Numbers, page 2 of 2")
        .accessibilityHint("Swipe across the dash to turn the page.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: withAnimation { page = .data }
            case .decrement: withAnimation { page = .cockpit }
            @unknown default: break
            }
        }
    }

    /// The grabber at the top of the data page, or at its side in landscape: drag it
    /// towards the map to shrink it to a third or hide it, back to bring it back; a tap
    /// steps through the three.
    private func mapHandle(room: Room, landscape: Bool) -> some View {
        func along(_ size: CGSize) -> CGFloat { landscape ? size.width : size.height }
        return Capsule()
            .fill(Color.secondary.opacity(0.6))
            .frame(width: landscape ? 5 : 36, height: landscape ? 36 : 5)
            .frame(width: landscape ? 22 : 120, height: landscape ? 120 : 22)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { lift = -along($0.translation) }
                    .onEnded { drag in
                        // Snap to the size nearest where the throw would end.
                        let target = room.restingMap + along(drag.predictedEndTranslation)
                        let nearest = PlaybackMapSize.allCases.min {
                            abs($0.height(of: room.fullMap) - target) < abs($1.height(of: room.fullMap) - target)
                        } ?? dataMap
                        withAnimation(.snappy) {
                            dataMap = nearest
                            lift = 0
                        }
                    }
            )
            .onTapGesture { withAnimation(.snappy) { stepMap(by: 1, wrapping: true) } }
            .accessibilityElement()
            .accessibilityLabel("Map size")
            .accessibilityValue(dataMap.name)
            .accessibilityHint(landscape ? "Drag left for more room for the numbers." : "Drag up for more room for the numbers.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAdjustableAction { direction in
                withAnimation(.snappy) { stepMap(by: direction == .increment ? 1 : -1, wrapping: false) }
            }
    }

    /// Moves to the next smaller map (`by` 1) or larger one (`by` -1).
    private func stepMap(by step: Int, wrapping: Bool) {
        let sizes = PlaybackMapSize.allCases
        let index = sizes.firstIndex(of: dataMap)! + step
        dataMap = wrapping ? sizes[(index + sizes.count) % sizes.count] : sizes[min(max(index, 0), sizes.count - 1)]
    }

    /// The map through the glass, up under the navigation bar.
    /// `showsButtons` is off when the data page leaves only a strip of map, too low for them.
    private func windscreen(_ sample: TrackTimeline.Sample, showsButtons: Bool) -> some View {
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
                if showsButtons && timeline.hasPosition { mapButtons.transition(.opacity) }
            }
    }

    /// The slider and its buttons in the dark of the footwell, where the wheel fades out:
    /// below the dash, or in landscape in one row below the map and the dash.
    private func controls(_ sample: TrackTimeline.Sample, compact: Bool) -> some View {
        let fade: CGFloat = compact ? 10 : 18
        return scrubber(sample, compact: compact)
            .frame(maxWidth: compact ? 760 : 620)
            .padding(.horizontal)
            .padding(.top, compact ? 6 : 4)
            .padding(.bottom, compact ? 4 : 8)
            .frame(maxWidth: .infinity)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [Self.footwell.opacity(0), Self.footwell],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: fade)
                    Self.footwell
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
                VStack(spacing: 0) {
                    slider(sample)
                    pageDots
                }
                position(sample)
                    .fixedSize()
                if timeline.hasPosition { axisPicker }
                rateButton
            }
        } else {
            VStack(spacing: 6) {
                pageDots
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

/// One page of the replay's pager, laid out over exactly the pager's frame. The pager's
/// pages don't get the screen's safe area right (after turning to landscape a page can
/// sit half a navigation bar too high, or half a corner inset to the side), so the page
/// ignores it, measures and shifts instead.
private struct PagerPage<Content: View>: View {
    var pager: CGRect
    /// How far right to move the page: run out into a horizontal safe area, the pager's
    /// pages sit half of it off to the side.
    var shift: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            content
                .padding(.top, pager.isEmpty ? 0 : pager.minY - frame.minY)
                .padding(.bottom, pager.isEmpty ? 0 : frame.maxY - pager.maxY)
                .padding(.leading, shift)
                .padding(.trailing, -shift)
        }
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
