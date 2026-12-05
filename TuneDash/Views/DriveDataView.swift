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

    init(_ timeline: TrackTimeline, maxPoints: Int = 360) {
        var topSpeed: Double?
        var topSpeedElapsed: TimeInterval = 0
        var maxRPM: Double?
        var maxRPMElapsed: TimeInterval = 0
        var recorded: TimeInterval = 0
        var flags = (advance: false, temperature: false, voltage: false, pressure: false, coil: false)

        let count = timeline.points.count
        let speeds = timeline.points.indices.map { timeline.sample(atElapsed: timeline.elapsed[$0]).speed }
        for i in 0..<count {
            let point = timeline.points[i]
            let t = timeline.elapsed[i]
            if i > 0, timeline.segmentIndex[i] == timeline.segmentIndex[i - 1] {
                recorded += t - timeline.elapsed[i - 1]
            }
            if let speed = speeds[i], speed > (topSpeed ?? -1) {
                topSpeed = speed
                topSpeedElapsed = t
            }
            if let live = point.ignition {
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
        }

        // Average each run of points that falls in the same bucket and segment, so long
        // drives plot quickly and the lines break at the gaps.
        var series: [Point] = []
        let buckets = max(1, min(maxPoints, count))
        var start = 0
        while start < count {
            let bucket = start * buckets / count
            var end = start + 1
            while end < count, end * buckets / count == bucket, timeline.segmentIndex[end] == timeline.segmentIndex[start] {
                end += 1
            }
            let range = start..<end
            let speedValues = range.compactMap { speeds[$0] }
            let rpmValues = range.compactMap { timeline.points[$0].ignition?.rpm }
            series.append(Point(
                id: series.count,
                elapsed: range.reduce(0) { $0 + timeline.elapsed[$1] } / Double(range.count),
                distance: range.reduce(0) { $0 + timeline.distances[$1] } / Double(range.count),
                segment: timeline.segmentIndex[start],
                speed: speedValues.isEmpty ? nil : speedValues.reduce(0, +) / Double(speedValues.count),
                rpm: rpmValues.isEmpty ? nil : rpmValues.reduce(0, +) / Double(rpmValues.count)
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
    }
}

/// The replay's second page: the same moment as the cockpit, as plain numbers. The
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
    /// Room to leave round the content: the navigation bar, the screen's corners and, in
    /// landscape, the playback controls laid over the page.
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
                            summary
                        }
                        .frame(maxWidth: .infinity)
                        charts
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    VStack(spacing: 12) {
                        liveValues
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
        // The navigation bar can't see this scroll view inside the pager, so it doesn't
        // shade itself as the numbers scroll under it; this does.
        .overlay(alignment: .top) {
            Rectangle()
                .fill(.bar)
                .frame(height: insets.top)
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .allowsHitTesting(false)
        }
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
        }
    }

    private func chartCard(
        title: String, unit: String, colour: Color, channel: SeriesChart.Channel, scale: Double, redline: Double?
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
            SeriesChart(
                series: stats.series, axis: axis, length: length, channel: channel, scale: scale,
                colour: colour, redline: redline, speedUnit: speedUnit, identity: timeline.startTime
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
                SummaryStat(title: "Distance", value: speedUnit.distance(meters: timeline.totalDistance))
                SummaryStat(title: "Duration", value: Self.duration(timeline.duration))
                if let average = stats.averageSpeed {
                    SummaryStat(title: "Avg. speed", value: String(format: "%.0f %@", speedUnit.speed(metersPerSecond: average), speedUnit.symbol))
                }
                SummaryStat(title: "Started", value: timeline.startTime.formatted(date: .omitted, time: .shortened))
            }
            if stats.topSpeed != nil || stats.maxRPM != nil {
                Text("Tap top speed or max rpm to jump there.")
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

    static let speedColour = Color.cyan
    static let rpmColour = Color.orange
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

/// The line of one channel over the drive. It only changes with the drive, the axis or
/// the unit, so playback doesn't redraw it; the playhead is laid over it.
private struct SeriesChart: View, Equatable {
    nonisolated enum Channel: Equatable { case speed, rpm }

    let series: [DriveStats.Point]
    let axis: PlaybackAxis
    let length: Double
    let channel: Channel
    let scale: Double
    let colour: Color
    let redline: Double?
    let speedUnit: SpeedUnit
    /// Tells drives apart without comparing their series.
    let identity: Date

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.identity == b.identity && a.axis == b.axis && a.length == b.length && a.channel == b.channel
            && a.scale == b.scale && a.redline == b.redline && a.speedUnit == b.speedUnit && a.series.count == b.series.count
    }

    var body: some View {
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

    private func label(_ v: Double) -> String {
        switch axis {
        case .time:
            Duration.seconds(v.rounded()).formatted(.time(pattern: length >= 3600 ? .hourMinute : .minuteSecond))
        case .distance:
            speedUnit.distance(meters: v)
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
