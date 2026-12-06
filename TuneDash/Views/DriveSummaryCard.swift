import SwiftUI

/// Takes the drive tile's place for a few seconds after a recording stops: what was
/// saved, with a way to the recordings.
struct DriveSummaryCard: View {
    let summary: DriveRecorder.Summary
    let unit: SpeedUnit
    var onShowRecordings: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Jewel(color: summary.isSaved ? Vintage.lamp : Vintage.amber, lit: true)
                    .frame(width: 14, height: 14)
                Text(title)
                    .font(Vintage.font(.headline, size: 17))
                    .foregroundStyle(Vintage.ivory)
                Spacer(minLength: 0)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Vintage.ivory.opacity(0.6))
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }

            if summary.isSaved {
                HStack(alignment: .bottom, spacing: 12) {
                    stat("TIME", duration)
                    stat("DISTANCE", summary.hasTrack ? unit.distance(meters: summary.distance) : "No GPS")
                    Spacer(minLength: 0)
                    Button(action: onShowRecordings) {
                        Label("View", systemImage: DashboardView.recordingsSymbol)
                            .font(Vintage.font(.subheadline, size: 15))
                            .padding(.vertical, -4)
                            .padding(.horizontal, -6)
                    }
                    .buttonStyle(TrimButtonStyle())
                    .accessibilityLabel("Show recordings")
                }
            }

            if let note {
                Text(note)
                    .font(Vintage.font(.caption, size: 12))
                    .foregroundStyle(Vintage.ivory.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .trimPlate(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        if summary.isDemo { return "Demo drive saved" }
        return summary.isSaved ? "Drive saved" : "Nothing recorded"
    }

    private var duration: String {
        Duration.seconds(summary.duration.rounded())
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
    }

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

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(Vintage.font(.caption, size: 11))
                .tracking(1.2)
                .foregroundStyle(Vintage.ivory.opacity(0.55))
            Text(value)
                .font(Vintage.font(.title3, size: 20))
                .monospacedDigit()
                .foregroundStyle(Vintage.ivory)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    VStack {
        DriveSummaryCard(
            summary: .init(fileName: "a.gpx", duration: 1834, distance: 23_400, points: 1800, ignitionPoints: 1800),
            unit: .kilometersPerHour, onShowRecordings: {}, onDismiss: {}
        )
        DriveSummaryCard(
            summary: .init(fileName: "a.gpx", duration: 754, distance: 5_230, points: 700, ignitionPoints: 0),
            unit: .milesPerHour, onShowRecordings: {}, onDismiss: {}
        )
        DriveSummaryCard(
            summary: .init(fileName: "a.gpx", duration: 412, distance: 0, points: 0, ignitionPoints: 0, samples: 405),
            unit: .kilometersPerHour, onShowRecordings: {}, onDismiss: {}
        )
        DriveSummaryCard(
            summary: .init(fileName: "a.gpx", duration: 38, distance: 0, points: 0, ignitionPoints: 0),
            unit: .kilometersPerHour, onShowRecordings: {}, onDismiss: {}
        )
    }
    .padding()
    .background(Color.black)
    .preferredColorScheme(.dark)
}
