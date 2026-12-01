import SwiftUI

/// Full-width tile above the readouts: GPS speed on the left, the Record
/// button on the right.
struct DriveTile: View {
    /// m/s, nil without a fix.
    let speed: Double?
    let access: LocationTracker.Access
    let unit: SpeedUnit
    let session: DriveRecorder.Session?
    var onSpeedTap: () -> Void
    var onRecordTap: () -> Void

    /// Below this, GPS jitter would show a parked car moving.
    private static let standstill = 0.5

    var body: some View {
        HStack(spacing: 12) {
            speedReadout
            recordButton
        }
        .padding(12)
        .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 14))
    }

    private var speedReadout: some View {
        Button(action: onSpeedTap) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Speed", systemImage: "location.north.line")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value)
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .opacity(shownSpeed == nil ? 0.45 : 1)
                    Text(caption)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(access == .notDetermined ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Speed")
        .accessibilityValue(shownSpeed == nil ? caption : "\(value) \(unit.symbol)")
    }

    private var shownSpeed: Double? {
        guard access == .allowed, let speed else { return nil }
        return speed < Self.standstill ? 0 : speed
    }

    private var value: String {
        shownSpeed.map { String(format: "%.0f", unit.speed(metersPerSecond: $0)) } ?? "—"
    }

    private var caption: String {
        switch access {
        case .notDetermined: "Tap to turn on"
        case .denied: "Location off"
        case .approximate: "Precise location off"
        case .allowed: unit.symbol
        }
    }

    private var recordButton: some View {
        Button(action: onRecordTap) {
            Group {
                if let session {
                    HStack(spacing: 8) {
                        Image(systemName: "record.circle.fill")
                            .foregroundStyle(.red)
                            .symbolEffect(.pulse)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(session.startedAt, style: .timer)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            Text(session.points == 0 ? "Waiting for GPS" : unit.distance(meters: session.distance))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .fixedSize()
                    }
                    .padding(.horizontal, 14)
                    .background(Color.red.opacity(0.16), in: .capsule)
                    .overlay(Capsule().strokeBorder(Color.red.opacity(0.5), lineWidth: 1))
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "record.circle")
                            .foregroundStyle(.red)
                        Text("Record")
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .background(Color.white.opacity(0.08), in: .capsule)
                }
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(session == nil ? "Record drive" : "Stop recording")
    }
}

#Preview("Idle") {
    DriveTile(speed: 23.6, access: .allowed, unit: .kilometersPerHour, session: nil, onSpeedTap: {}, onRecordTap: {})
        .padding()
        .background(Color.black)
        .preferredColorScheme(.dark)
}

#Preview("Recording") {
    VStack {
        DriveTile(
            speed: 13.9, access: .allowed, unit: .kilometersPerHour,
            session: .init(url: URL(filePath: "/tmp/a.gpx"), startedAt: .now - 754, points: 700, distance: 5_230),
            onSpeedTap: {}, onRecordTap: {}
        )
        DriveTile(
            speed: nil, access: .allowed, unit: .milesPerHour,
            session: .init(url: URL(filePath: "/tmp/a.gpx"), startedAt: .now - 4),
            onSpeedTap: {}, onRecordTap: {}
        )
        DriveTile(speed: nil, access: .notDetermined, unit: .kilometersPerHour, session: nil, onSpeedTap: {}, onRecordTap: {})
    }
    .padding()
    .background(Color.black)
    .preferredColorScheme(.dark)
}
