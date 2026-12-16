import Charts
import SwiftUI
import TuneProtocol
import TuneTrack

/// What a replay's data page needs beyond the timeline itself: the drive's summary, which
/// channels it has, and a thinned-out series to plot. Worked out once, off the main actor,
/// when the drive is read.
nonisolated struct DriveStats: Sendable {
    /// One plotted point: an average over a short stretch of the drive.
    struct Point: Sendable, Identifiable {
        var id: Int
        var elapsed: TimeInterval
        /// Meters from the start.
        var distance: Double
        var segment: Int
        /// m/s.
        var speed: Double?
        var rpm: Double?
        /// g, toward the right and along the car.
        var lateral: Double?
        var longitudinal: Double?
    }

    /// A moment's g-forces, for the friction circle.
    struct GPoint: Sendable {
        var lateral: Double
        var longitudinal: Double
    }

    /// The strongest g-force of one kind, signed, and when in the drive.
    struct Extreme: Sendable {
        var g: Double
        var elapsed: TimeInterval
    }

    /// m/s, and when in the drive.
    let topSpeed: Double?
    let topSpeedElapsed: TimeInterval
    let maxRPM: Double?
    let maxRPMElapsed: TimeInterval
    /// m/s over the time actually recorded, not counting the gaps between segments.
    let averageSpeed: Double?
    let hasAdvance: Bool
    let hasTemperature: Bool
    let hasVoltage: Bool
    let hasPressure: Bool
    let hasCoilCurrent: Bool
    let series: [Point]
    /// The strongest sideways peak, either way.
    let maxCornering: Extreme?
    let maxBraking: Extreme?
    let maxAcceleration: Extreme?
    /// Every recorded moment's g-forces, thinned out for long drives.
    let gPoints: [GPoint]
    /// The friction circle's and the chart's range, ± g: a step of 0.25 g that
    /// fits the drive's averages, at least 0.5 g.
    let gScale: Double
    var hasGForce: Bool { !gPoints.isEmpty }

    init(_ timeline: TrackTimeline, maxPoints: Int = 360, maxGPoints: Int = 1500) {
        var topSpeed: Double?
        var topSpeedElapsed: TimeInterval = 0
        var maxRPM: Double?
        var maxRPMElapsed: TimeInterval = 0
        var recorded: TimeInterval = 0
        var flags = (advance: false, temperature: false, voltage: false, pressure: false, coil: false)
        var maxCornering: Extreme?
        var maxBraking: Extreme?
        var maxAcceleration: Extreme?
        var gPoints: [GPoint] = []
        var largestG = 0.0

        // Every moment recorded, readings without a GPS fix included, so a drive
        // with no track still has its revs.
        let moments = timeline.recordedElapsed.map { timeline.sample(atElapsed: $0) }
        var segments: [Int] = []
        for i in moments.indices {
            let t = moments[i].elapsed
            let continues = timeline.continuesRecording(at: i)
            segments.append(i == 0 ? 0 : segments[i - 1] + (continues ? 0 : 1))
            // Only time with a fix on both sides counts toward the average speed.
            if continues, moments[i].hasFix, moments[i - 1].hasFix { recorded += t - moments[i - 1].elapsed }
            if let speed = moments[i].speed, speed > (topSpeed ?? -1) {
                topSpeed = speed
                topSpeedElapsed = t
            }
            if let live = moments[i].ignition {
                if let rpm = live.rpm, rpm > (maxRPM ?? -1) {
                    maxRPM = rpm
                    maxRPMElapsed = t
                }
                flags.advance = flags.advance || live.advance != nil
                flags.temperature = flags.temperature || live.temperature != nil
                flags.voltage = flags.voltage || live.voltage != nil
                flags.pressure = flags.pressure || live.manifoldPressure != nil
                flags.coil = flags.coil || live.coilCurrent != nil
            }
            if let g = moments[i].gForce {
                gPoints.append(GPoint(lateral: g.lateral, longitudinal: g.longitudinal))
                largestG = max(largestG, abs(g.lateral), abs(g.longitudinal))
                if abs(g.lateralPeak) > abs(maxCornering?.g ?? 0) { maxCornering = Extreme(g: g.lateralPeak, elapsed: t) }
                if g.longitudinalPeak < (maxBraking?.g ?? 0) { maxBraking = Extreme(g: g.longitudinalPeak, elapsed: t) }
                if g.longitudinalPeak > (maxAcceleration?.g ?? 0) { maxAcceleration = Extreme(g: g.longitudinalPeak, elapsed: t) }
            }
        }
        if gPoints.count > maxGPoints {
            let step = Double(gPoints.count) / Double(maxGPoints)
            gPoints = (0..<maxGPoints).map { gPoints[Int(Double($0) * step)] }
        }

        // Average each run of moments that falls in the same bucket and stretch, so long
        // drives plot quickly and the lines break at the gaps.
        let count = moments.count
        var series: [Point] = []
        let buckets = max(1, min(maxPoints, count))
        var start = 0
        while start < count {
            let bucket = start * buckets / count
            var end = start + 1
            while end < count, end * buckets / count == bucket, segments[end] == segments[start] {
                end += 1
            }
            let range = start..<end
            let speedValues = range.compactMap { moments[$0].speed }
            let rpmValues = range.compactMap { moments[$0].ignition?.rpm }
            let gValues = range.compactMap { moments[$0].gForce }
            series.append(Point(
                id: series.count,
                elapsed: range.reduce(0) { $0 + moments[$1].elapsed } / Double(range.count),
                distance: range.reduce(0) { $0 + moments[$1].distance } / Double(range.count),
                segment: segments[start],
                speed: speedValues.isEmpty ? nil : speedValues.reduce(0, +) / Double(speedValues.count),
                rpm: rpmValues.isEmpty ? nil : rpmValues.reduce(0, +) / Double(rpmValues.count),
                lateral: gValues.isEmpty ? nil : gValues.reduce(0) { $0 + $1.lateral } / Double(gValues.count),
                longitudinal: gValues.isEmpty ? nil : gValues.reduce(0) { $0 + $1.longitudinal } / Double(gValues.count)
            ))
            start = end
        }

        self.topSpeed = topSpeed
        self.topSpeedElapsed = topSpeedElapsed
        self.maxRPM = maxRPM
        self.maxRPMElapsed = maxRPMElapsed
        averageSpeed = recorded > 0 ? timeline.totalDistance / recorded : nil
        hasAdvance = flags.advance
        hasTemperature = flags.temperature
        hasVoltage = flags.voltage
        hasPressure = flags.pressure
        hasCoilCurrent = flags.coil
        self.series = series
        self.maxCornering = maxCornering
        self.maxBraking = maxBraking
        self.maxAcceleration = maxAcceleration
        self.gPoints = gPoints
        gScale = min(max(0.5, (largestG * 1.1 / 0.25).rounded(.up) * 0.25), 2)
    }
}

/// The other side of the replay's dash: the same moment as the cockpit, as plain numbers. The
/// readings at the playhead, the drive's speed and revs plotted with the playhead on
/// them, and a summary of the whole drive.
struct DriveDataView: View {
    let drive: LoadedDrive
    let sample: TrackTimeline.Sample
    let axis: PlaybackAxis
    let speedUnit: SpeedUnit
    let temperatureUnit: TemperatureUnit
    let redline: Double
    /// Side by side rather than one column, for landscape.
    let wide: Bool
    /// Room to leave round the content: the screen's corners and, in landscape, the
    /// playback controls laid over the page.
    var insets = EdgeInsets()
    /// Moves the playhead, in seconds from the start.
    var seek: (TimeInterval) -> Void

    private var timeline: TrackTimeline { drive.timeline }
    private var stats: DriveStats { drive.stats }

    var body: some View {
        ScrollView {
            Group {
                if wide {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 12) {
                            liveValues
                            gForces
                            summary
                        }
                        .frame(maxWidth: .infinity)
                        charts
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    VStack(spacing: 12) {
                        liveValues
                        gForces
                        summary
                        charts
                    }
                }
            }
            .frame(maxWidth: wide ? 1100 : 640)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .contentMargins(.top, insets.top, for: .scrollContent)
        .contentMargins(.bottom, insets.bottom, for: .scrollContent)
        .contentMargins(.leading, insets.leading, for: .scrollContent)
        .contentMargins(.trailing, insets.trailing, for: .scrollContent)
        .scrollIndicators(.hidden)
        .background(Color(.systemBackground))
    }

    // MARK: - Live values

    private var live: LiveData? { sample.ignition }

    private var liveValues: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                BigReading(
                    title: "Speed",
                    value: sample.speed.map { String(format: "%.0f", speedUnit.speed(metersPerSecond: $0)) },
                    unit: speedUnit.symbol, tint: Self.speedColour
                )
                BigReading(
                    title: "Engine speed",
                    value: live?.rpm.map { String(format: "%.0f", ($0 / 10).rounded() * 10) },
                    unit: "rpm",
                    tint: (live?.rpm ?? 0) >= redline ? .red : Self.rpmColour
                )
            }
            let small = smallReadings
            if !small.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: min(small.count, 3)), spacing: 10) {
                    ForEach(small, id: \.title) { reading in
                        SmallReading(reading: reading)
                    }
                }
            }
            if !timeline.hasIgnition {
                Label("This drive was recorded without ignition data.", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var smallReadings: [SmallReading.Reading] {
        var readings: [SmallReading.Reading] = []
        if stats.hasAdvance {
            readings.append(.init(title: "Ignition advance", value: live?.advance.map { String(format: "%.1f", $0) }, unit: "°"))
        }
        if stats.hasTemperature {
            readings.append(.init(
                title: "Ignition temp.",
                value: live?.temperature.map { String(format: "%.0f", temperatureUnit.value(celsius: $0)) },
                unit: temperatureUnit.symbol
            ))
        }
        if stats.hasVoltage {
            readings.append(.init(title: "Battery", value: live?.voltage.map { String(format: "%.1f", $0) }, unit: "V"))
        }
        if stats.hasPressure {
            readings.append(.init(title: "Manifold", value: live?.manifoldPressure.map { String(format: "%.0f", $0) }, unit: "kPa"))
        }
        if stats.hasCoilCurrent {
            readings.append(.init(title: "Coil current", value: live?.coilCurrent.map { String(format: "%.1f", $0) }, unit: "A"))
        }
        return readings
    }

    // MARK: - Charts

    private var charts: some View {
        VStack(spacing: 10) {
            chartCard(title: "Speed", unit: speedUnit.symbol, colour: Self.speedColour, channel: .speed, scale: speedUnit.speed(metersPerSecond: 1), redline: nil)
            if timeline.hasIgnition {
                chartCard(title: "Engine speed", unit: "rpm", colour: Self.rpmColour, channel: .rpm, scale: 1, redline: redline)
            }
            if stats.hasGForce {
                chartCard(
                    title: "G-forces", unit: "g", colour: Self.lateralColour, channel: .gForce, scale: 1, redline: nil,
                    range: -stats.gScale...stats.gScale,
                    legend: [("Cornering, + right", Self.lateralColour), ("Along, + speeding up", Self.longitudinalColour)]
                )
            }
        }
    }

    private func chartCard(
        title: String, unit: String, colour: Color, channel: SeriesChart.Channel, scale: Double, redline: Double?,
        range: ClosedRange<Double>? = nil, legend: [(String, Color)] = []
    ) -> some View {
        let length = max(axis == .time ? timeline.duration : timeline.totalDistance, 1)
        let playhead = axis == .time ? sample.elapsed : sample.distance
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(axis == .time ? "over time" : "over distance")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            if !legend.isEmpty {
                HStack(spacing: 12) {
                    ForEach(legend, id: \.0) { name, colour in
                        Label {
                            Text(name)
                        } icon: {
                            Capsule().fill(colour).frame(width: 12, height: 3)
                        }
                        .labelStyle(.titleAndIcon)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            SeriesChart(
                series: stats.series, axis: axis, length: length, channel: channel, scale: scale,
                colour: colour, redline: redline, range: range, speedUnit: speedUnit, identity: timeline.startTime
            )
            .equatable()
            .frame(height: wide ? 120 : 110)
            .overlayPreferenceValue(PlotFrameKey.self) { frame in
                GeometryReader { proxy in
                    if let frame {
                        let plot = proxy[frame]
                        let x = plot.minX + plot.width * min(max(playhead / length, 0), 1)
                        Rectangle()
                            .fill(Color.primary)
                            .frame(width: 2, height: plot.height)
                            .position(x: x, y: plot.midY)
                            .allowsHitTesting(false)
                        // Tap anywhere on the plot to move the playhead there.
                        Color.clear
                            .contentShape(.rect)
                            .frame(width: plot.width, height: plot.height)
                            .position(x: plot.midX, y: plot.midY)
                            .onTapGesture(coordinateSpace: .local) { location in
                                let value = Double((location.x / plot.width)) * length
                                seek(axis == .time ? value : timeline.elapsed(atDistance: value))
                            }
                    }
                }
            }
        }
        .padding(12)
        .card()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) chart")
        .accessibilityHint("Tap the chart to move the playhead.")
    }

    // MARK: - Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Drive summary")
                .font(.subheadline.weight(.semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), alignment: .leading, spacing: 12) {
                SummaryStat(
                    title: "Top speed",
                    value: stats.topSpeed.map { String(format: "%.0f %@", speedUnit.speed(metersPerSecond: $0), speedUnit.symbol) } ?? "—",
                    action: stats.topSpeed == nil ? nil : { seek(stats.topSpeedElapsed) }
                )
                SummaryStat(
                    title: "Max rpm",
                    value: stats.maxRPM.map { String(format: "%.0f rpm", ($0 / 10).rounded() * 10) } ?? "—",
                    action: stats.maxRPM == nil ? nil : { seek(stats.maxRPMElapsed) }
                )
                SummaryStat(title: "Distance", value: timeline.hasPosition ? speedUnit.distance(meters: timeline.totalDistance) : "No GPS")
                SummaryStat(title: "Duration", value: Self.duration(timeline.duration))
                if let average = stats.averageSpeed {
                    SummaryStat(title: "Avg. speed", value: String(format: "%.0f %@", speedUnit.speed(metersPerSecond: average), speedUnit.symbol))
                }
                SummaryStat(title: "Started", value: timeline.startTime.formatted(date: .omitted, time: .shortened))
                if let cornering = stats.maxCornering {
                    SummaryStat(
                        title: "Max cornering",
                        value: Self.g(cornering.g) + (cornering.g < 0 ? " left" : " right"),
                        action: { seek(cornering.elapsed) }
                    )
                }
                if let braking = stats.maxBraking {
                    SummaryStat(title: "Max braking", value: Self.g(braking.g), action: { seek(braking.elapsed) })
                }
                if let acceleration = stats.maxAcceleration {
                    SummaryStat(title: "Max accel.", value: Self.g(acceleration.g), action: { seek(acceleration.elapsed) })
                }
            }
            if stats.topSpeed != nil || stats.maxRPM != nil || stats.hasGForce {
                Text("Tap a value with an arrow to jump there.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.rounded())
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
    }

    // MARK: - G-forces

    @ViewBuilder
    private var gForces: some View {
        if stats.hasGForce {
            GForceCard(
                current: sample.gForce,
                // The last 4 seconds, oldest first.
                trail: stride(from: 20, through: 0, by: -1).map { timeline.gForce(atElapsed: sample.elapsed - Double($0) * 0.2) },
                points: stats.gPoints, scale: stats.gScale, identity: timeline.startTime
            )
        }
    }

    /// `0.5`, `0.75`, `1`: two decimals at most, without trailing zeros.
    static func trimmed(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// `0.42 g`, without a sign: the words around it say which way.
    static func g(_ value: Double) -> String {
        String(format: "%.2f g", abs(value))
    }

    static let speedColour = Color.cyan
    static let rpmColour = Color.orange
    static let lateralColour = Color.purple
    static let longitudinalColour = Color.green
}

// MARK: - Pieces

private struct BigReading: View {
    let title: String
    let value: String?
    let unit: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value ?? "—")
                    .font(.system(size: 48, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(value == nil ? .secondary : tint)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(unit)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(value.map { "\($0) \(unit)" } ?? "No reading")
    }
}

private struct SmallReading: View {
    struct Reading {
        var title: String
        var value: String?
        var unit: String
    }

    let reading: Reading

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(reading.title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(reading.value ?? "—")
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(reading.unit)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct SummaryStat: View {
    let title: String
    let value: String
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { content(linked: true) }
                .buttonStyle(.plain)
                .accessibilityHint("Moves the playhead there.")
        } else {
            content(linked: false)
        }
    }

    private func content(linked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Text(title)
                if linked {
                    Image(systemName: "arrow.forward.circle.fill")
                        .foregroundStyle(.tint)
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The car's g-forces at the playhead: a friction circle and the two readings beside it.
private struct GForceCard: View {
    let current: GForce?
    /// Oldest first, ending at the playhead; nil where none were recorded.
    let trail: [GForce?]
    let points: [DriveStats.GPoint]
    let scale: Double
    let identity: Date

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            FrictionCircle(current: current, trail: trail, points: points, scale: scale, identity: identity)
                .frame(width: 150, height: 150)
            VStack(alignment: .leading, spacing: 10) {
                Text("G-forces")
                    .font(.subheadline.weight(.semibold))
                GReading(
                    title: "Cornering", value: current?.lateral, colour: DriveDataView.lateralColour,
                    negative: "left", positive: "right"
                )
                GReading(
                    title: "Along the car", value: current?.longitudinal, colour: DriveDataView.longitudinalColour,
                    negative: "braking", positive: "speeding up"
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private struct GReading: View {
    let title: String
    let value: Double?
    let colour: Color
    let negative: String
    let positive: String

    /// Below this, in g, no direction is given.
    private static let still = 0.02

    private var direction: String? {
        guard let value, abs(value) >= Self.still else { return nil }
        return value < 0 ? negative : positive
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value.map { String(format: "%.2f", abs($0)) } ?? "—")
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(value == nil ? .secondary : colour)
                    .contentTransition(.numericText())
                Text("g")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                if let direction {
                    Text(direction)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value.map { v in DriveDataView.g(v) + (direction.map { " " + $0 } ?? "") } ?? "No reading")
    }
}

/// A g-g diagram: cornering across, along the car up (speeding up) and down (braking).
/// The whole drive shows as faint dots, the last seconds as a fading trail, and the
/// playhead as a dot.
private struct FrictionCircle: View {
    let current: GForce?
    let trail: [GForce?]
    let points: [DriveStats.GPoint]
    let scale: Double
    let identity: Date

    var body: some View {
        ZStack {
            FrictionCircleBackground(points: points, scale: scale, identity: identity)
                .equatable()
            Canvas { context, size in
                let plot = FrictionCirclePlot(size: size, scale: scale)
                // The trail, fading toward its start, broken where nothing was recorded.
                for i in trail.indices.dropFirst() {
                    guard let a = trail[i - 1], let b = trail[i] else { continue }
                    var path = Path()
                    path.move(to: plot.point(a.lateral, a.longitudinal))
                    path.addLine(to: plot.point(b.lateral, b.longitudinal))
                    let opacity = Double(i) / Double(trail.count - 1)
                    context.stroke(path, with: .color(DriveDataView.lateralColour.opacity(opacity)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
                if let current {
                    let p = plot.point(current.lateral, current.longitudinal)
                    let dot = Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
                    context.fill(dot, with: .color(DriveDataView.lateralColour))
                    context.stroke(dot, with: .color(Color(.systemBackground)), lineWidth: 2)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Friction circle")
        .accessibilityValue(current.map {
            "Cornering \(DriveDataView.g($0.lateral)), along the car \(DriveDataView.g($0.longitudinal))"
        } ?? "No reading")
    }
}

/// Where a g-force goes in the friction circle.
private struct FrictionCirclePlot {
    let centre: CGPoint
    let radius: Double
    let scale: Double

    init(size: CGSize, scale: Double) {
        centre = CGPoint(x: size.width / 2, y: size.height / 2)
        // Room for the labels round the edge.
        radius = min(size.width, size.height) / 2 - 12
        self.scale = scale
    }

    /// Right and up are positive; anything past the outer ring sits on it.
    func point(_ lateral: Double, _ longitudinal: Double) -> CGPoint {
        var x = lateral / scale, y = longitudinal / scale
        let length = (x * x + y * y).squareRoot()
        if length > 1 {
            x /= length
            y /= length
        }
        return CGPoint(x: centre.x + x * radius, y: centre.y - y * radius)
    }
}

/// Rings, axes, labels and the whole drive's dots, which don't change during playback.
private struct FrictionCircleBackground: View, Equatable {
    let points: [DriveStats.GPoint]
    let scale: Double
    let identity: Date

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.identity == b.identity && a.scale == b.scale && a.points.count == b.points.count
    }

    var body: some View {
        Canvas { context, size in
            let plot = FrictionCirclePlot(size: size, scale: scale)
            let c = plot.centre, r = plot.radius
            let grid = GraphicsContext.Shading.color(.secondary.opacity(0.35))

            // A ring every 0.25 g, the outer one labelled.
            var step = 0.25
            while step <= scale + 1e-9 {
                let ring = r * step / scale
                context.stroke(
                    Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: ring * 2, height: ring * 2)),
                    with: grid, style: StrokeStyle(lineWidth: abs(step - scale) < 1e-9 ? 1 : 0.5, dash: abs(step - scale) < 1e-9 ? [] : [2, 3])
                )
                step += 0.25
            }
            var axes = Path()
            axes.move(to: CGPoint(x: c.x - r, y: c.y))
            axes.addLine(to: CGPoint(x: c.x + r, y: c.y))
            axes.move(to: CGPoint(x: c.x, y: c.y - r))
            axes.addLine(to: CGPoint(x: c.x, y: c.y + r))
            context.stroke(axes, with: grid, lineWidth: 0.5)

            for point in points {
                let p = plot.point(point.lateral, point.longitudinal)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 1.25, y: p.y - 1.25, width: 2.5, height: 2.5)), with: .color(.secondary.opacity(0.3)))
            }

            let font = Font.system(size: 9, weight: .medium)
            func label(_ text: String, at point: CGPoint) {
                context.draw(Text(text).font(font).foregroundStyle(.secondary), at: point)
            }
            label("ACCEL", at: CGPoint(x: c.x, y: c.y - r - 6))
            label("BRAKE", at: CGPoint(x: c.x, y: c.y + r + 6))
            label("L", at: CGPoint(x: c.x - r - 6, y: c.y))
            label("R", at: CGPoint(x: c.x + r + 6, y: c.y))
            label(DriveDataView.trimmed(scale) + " g", at: CGPoint(x: c.x + r * 0.71 + 12, y: c.y - r * 0.71 - 6))
        }
    }
}

/// The line of one channel over the drive. It only changes with the drive, the axis or
/// the unit, so playback doesn't redraw it; the playhead is laid over it.
private struct SeriesChart: View, Equatable {
    nonisolated enum Channel: Equatable { case speed, rpm, gForce }

    let series: [DriveStats.Point]
    let axis: PlaybackAxis
    let length: Double
    let channel: Channel
    let scale: Double
    let colour: Color
    let redline: Double?
    /// The y axis's range; automatic when nil.
    let range: ClosedRange<Double>?
    let speedUnit: SpeedUnit
    /// Tells drives apart without comparing their series.
    let identity: Date

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.identity == b.identity && a.axis == b.axis && a.length == b.length && a.channel == b.channel
            && a.scale == b.scale && a.redline == b.redline && a.range == b.range && a.speedUnit == b.speedUnit
            && a.series.count == b.series.count
    }

    var body: some View {
        if channel == .gForce {
            gForceChart
        } else {
            lineChart
        }
    }

    /// Cornering and along the car, about a zero line.
    private var gForceChart: some View {
        Chart {
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(.secondary.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1))
            ForEach(series) { point in
                let x = axis == .time ? point.elapsed : point.distance
                if let lateral = point.lateral {
                    LineMark(x: .value("Position", x), y: .value("g", lateral), series: .value("Line", "lateral \(point.segment)"))
                        .foregroundStyle(DriveDataView.lateralColour)
                        .lineStyle(StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                }
                if let longitudinal = point.longitudinal {
                    LineMark(x: .value("Position", x), y: .value("g", longitudinal), series: .value("Line", "longitudinal \(point.segment)"))
                        .foregroundStyle(DriveDataView.longitudinalColour)
                        .lineStyle(StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                }
            }
        }
        .chartYScale(domain: range ?? -1...1)
        .modifier(SeriesAxes(axis: axis, length: length, label: label))
    }

    private var lineChart: some View {
        Chart {
            ForEach(series) { point in
                if let y = channel == .speed ? point.speed : point.rpm {
                    let x = axis == .time ? point.elapsed : point.distance
                    AreaMark(x: .value("Position", x), y: .value("Value", y * scale), series: .value("Segment", point.segment))
                        .foregroundStyle(LinearGradient(colors: [colour.opacity(0.35), colour.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Position", x), y: .value("Value", y * scale), series: .value("Segment", point.segment))
                        .foregroundStyle(colour)
                        .lineStyle(StrokeStyle(lineWidth: 1.8, lineJoin: .round))
                }
            }
            if let redline {
                RuleMark(y: .value("Redline", redline))
                    .foregroundStyle(.red.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .modifier(SeriesAxes(axis: axis, length: length, label: label))
    }

    private func label(_ v: Double) -> String {
        switch axis {
        case .time:
            Duration.seconds(v.rounded()).formatted(.time(pattern: length >= 3600 ? .hourMinute : .minuteSecond))
        case .distance:
            speedUnit.distance(meters: v)
        }
    }
}

/// The x axis over the drive, the y axis on the left, and the plot's frame
/// passed up for the playhead.
private struct SeriesAxes: ViewModifier {
    let axis: PlaybackAxis
    let length: Double
    let label: (Double) -> String

    func body(content: Content) -> some View {
        content
            .chartXScale(domain: 0...length)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { mark in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = mark.as(Double.self) { Text(label(v)) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3))
            }
            .chartOverlay { proxy in
                GeometryReader { _ in
                    Color.clear.preference(key: PlotFrameKey.self, value: proxy.plotFrame)
                }
            }
    }
}

private struct PlotFrameKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

private extension View {
    func card() -> some View {
        background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Ten minutes of winding road. The first minute has no g-forces, as while the
/// recorder learns which way is forward.
private func previewDrive() -> LoadedDrive {
    let start = Date(timeIntervalSince1970: 1_796_108_112)
    let points = (0..<600).map { i -> TrackPoint in
        let a = Double(i) / 600 * 2 * .pi
        var live = LiveData()
        live.rpm = 2400 + 1100 * sin(a * 9)
        live.advance = 24 + 6 * sin(a * 9)
        live.temperature = 30 + Double(i) / 20
        live.voltage = 14.1
        let lateral = 0.38 * sin(a * 23) + 0.08 * sin(a * 61)
        let longitudinal = 0.22 * cos(a * 9) - (i % 97 < 4 ? 0.35 : 0)
        let g = GForce(
            lateral: lateral, longitudinal: longitudinal,
            lateralPeak: lateral * 1.25, longitudinalPeak: longitudinal * 1.3
        )
        return TrackPoint(
            time: start.addingTimeInterval(Double(i)),
            latitude: 48.1374 + 0.01 * sin(a), longitude: 11.5755 + 0.015 * cos(a),
            speed: 18 + 8 * sin(a * 9), ignition: live, gForce: i < 60 ? nil : g
        )
    }
    return try! LoadedDrive(track: GPXTrack(segments: [points]))
}

#Preview("Data page with g-forces") {
    let drive = previewDrive()
    DriveDataView(
        drive: drive, sample: drive.timeline.sample(atElapsed: 247.5), axis: .time,
        speedUnit: .kilometersPerHour, temperatureUnit: .celsius, redline: 5500, wide: false
    ) { _ in }
    .preferredColorScheme(.dark)
}

#Preview("Wide data page with g-forces") {
    let drive = previewDrive()
    DriveDataView(
        drive: drive, sample: drive.timeline.sample(atElapsed: 247.5), axis: .time,
        speedUnit: .kilometersPerHour, temperatureUnit: .celsius, redline: 5500, wide: true
    ) { _ in }
}
