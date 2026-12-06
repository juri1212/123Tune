import SwiftUI

/// Lies over the drive tile for a few seconds after a recording stops, at the tile's
/// size so nothing on the dashboard moves: what was saved, with a way to the recordings.
struct DriveSummaryCard: View {
    let summary: DriveRecorder.Summary
    let unit: SpeedUnit
    var onShowRecordings: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Jewel(color: summary.isSaved && caveat == nil ? Vintage.lamp : Vintage.amber, lit: true)
                    .frame(width: 14, height: 14)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 0) {
                        Text(title.uppercased())
                            .foregroundStyle(Vintage.ivory.opacity(0.55))
                        if let caveat {
                            Text(" · " + caveat.uppercased())
                                .foregroundStyle(Vintage.amber)
                        }
                    }
                    .font(Vintage.font(.caption, size: 11))
                    .tracking(1.2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Text(stats)
                        .font(Vintage.font(.title3, size: summary.isSaved ? 20 : 15))
                        .monospacedDigit()
                        .foregroundStyle(Vintage.ivory.opacity(summary.isSaved ? 1 : 0.7))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue([stats, note].compactMap { $0 }.joined(separator: ". "))

            if summary.isSaved {
                Button(action: onShowRecordings) {
                    Label("View", systemImage: DashboardView.recordingsSymbol)
                        .labelStyle(.titleAndIcon)
                        .font(Vintage.font(.subheadline, size: 15))
                        .foregroundStyle(Vintage.ivory)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .trimPlate(Capsule(), lineWidth: 2)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show recordings")
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Vintage.ivory.opacity(0.6))
                    .frame(width: 32, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
    }

    /// Time and distance, or why nothing was kept.
    private var stats: String {
        guard summary.isSaved else { return "No GPS or ignition data arrived" }
        let distance = summary.hasTrack ? unit.distance(meters: summary.distance) : "engine data only"
        return "\(duration) · \(distance)"
    }

    /// A word on what's missing from a saved drive, beside the title.
    private var caveat: String? {
        guard summary.isSaved, !summary.isDemo else { return nil }
        if !summary.hasTrack { return "No GPS" }
        if summary.samples > 0 { return "GPS gaps" }
        if summary.ignitionPoints == 0 { return "No ignition" }
        if summary.ignitionPoints < summary.points { return "Partial ignition" }
        return nil
    }

    private var title: String {
        if summary.isDemo { return "Demo drive saved" }
        return summary.isSaved ? "Drive saved" : "Nothing recorded"
    }

    private var duration: String {
        Duration.seconds(summary.duration.rounded())
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
    }

    /// The whole story, read by VoiceOver; the caveat is its short form on screen.
    private var note: String? {
        if !summary.isSaved {
            return "Neither a GPS fix nor ignition data arrived, so no file was kept. Without GPS, a recording still keeps the ignition's readings while the 123\\TUNE+ is connected."
        }
        if summary.isDemo { return "The sample run up the Kesselberg hairpins, as far as it got, with simulated readings." }
        if !summary.hasTrack { return "No GPS fix arrived, so there's no track. The ignition's readings are saved and play back on the gauges." }
        if summary.samples > 0 { return "GPS was lost for part of the drive. The ignition's readings from then are saved without a track." }
        if summary.ignitionPoints == 0 { return "Recorded without ignition data." }
        if summary.ignitionPoints < summary.points {
            return "\(summary.ignitionPoints) of \(summary.points) points have ignition data."
        }
        return nil
    }
}

#Preview {
    VStack {
        DriveSummaryCard(
            summary: .init(fileName: "a.gpx", duration: 1834, distance: 23_400, points: 1800, ignitionPoints: 1800),
            unit: .kilometersPerHour, onShowRecordings: {}, onDismiss: {}
        )
        .padding(.vertical, 10).padding(.horizontal, 14)
        .trimPlate(RoundedRectangle(cornerRadius: 16, style: .continuous))
        DriveSummaryCard(
            summary: .init(fileName: "a.gpx", duration: 754, distance: 5_230, points: 700, ignitionPoints: 0),
            unit: .milesPerHour, onShowRecordings: {}, onDismiss: {}
        )
        .padding(.vertical, 10).padding(.horizontal, 14)
        .trimPlate(RoundedRectangle(cornerRadius: 16, style: .continuous))
        DriveSummaryCard(
            summary: .init(fileName: "a.gpx", duration: 412, distance: 0, points: 0, ignitionPoints: 0, samples: 405),
            unit: .kilometersPerHour, onShowRecordings: {}, onDismiss: {}
        )
        .padding(.vertical, 10).padding(.horizontal, 14)
        .trimPlate(RoundedRectangle(cornerRadius: 16, style: .continuous))
        DriveSummaryCard(
            summary: .init(fileName: "a.gpx", duration: 38, distance: 0, points: 0, ignitionPoints: 0),
            unit: .kilometersPerHour, onShowRecordings: {}, onDismiss: {}
        )
        .padding(.vertical, 10).padding(.horizontal, 14)
        .trimPlate(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    .padding()
    .background(Color.black)
    .preferredColorScheme(.dark)
}
