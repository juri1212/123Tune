import SwiftUI

/// Plate under the small gauges: GPS speed on the left, the Record button on the right.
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
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .trimPlate(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var speedReadout: some View {
        Button(action: onSpeedTap) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SPEED")
                    .font(Vintage.font(.caption, size: 11))
                    .tracking(1.2)
                    .foregroundStyle(Vintage.ivory.opacity(0.55))
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(Vintage.font(.title2, size: 26))
                        .monospacedDigit()
                        .foregroundStyle(Vintage.ivory.opacity(shownSpeed == nil ? 0.4 : 1))
                    Text(caption)
                        .font(Vintage.font(.footnote, size: 13))
                        .foregroundStyle(access == .notDetermined ? Vintage.amber : Vintage.ivory.opacity(0.6))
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

    /// A ruby jewel, lit while recording, as on a period warning lamp.
    private var recordButton: some View {
        Button(action: onRecordTap) {
            HStack(spacing: 8) {
                Jewel(color: Vintage.ruby, lit: session != nil)
                    .frame(width: 16, height: 16)
                if let session {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(session.startedAt, style: .timer)
                            .font(Vintage.font(.subheadline, size: 15))
                            .monospacedDigit()
                            .foregroundStyle(Vintage.ivory)
                        Text(recordingDetail(session))
                            .font(Vintage.font(.caption, size: 11))
                            .foregroundStyle(Vintage.ivory.opacity(0.6))
                    }
                    .fixedSize()
                } else {
                    Text("Record")
                        .font(Vintage.font(.subheadline, size: 15))
                        .foregroundStyle(Vintage.ivory)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 16)
            .frame(minHeight: 44)
            .trimPlate(Capsule(), lineWidth: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(session == nil ? "Record drive" : "Stop recording")
    }

    private func recordingDetail(_ session: DriveRecorder.Session) -> String {
        if session.isDemo { return "Demo drive" }
        return session.points == 0 ? "Waiting for GPS" : unit.distance(meters: session.distance)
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
        DriveTile(
            speed: nil, access: .notDetermined, unit: .kilometersPerHour,
            session: .init(url: nil, startedAt: .now - 38, isDemo: true),
            onSpeedTap: {}, onRecordTap: {}
        )
        DriveTile(speed: nil, access: .notDetermined, unit: .kilometersPerHour, session: nil, onSpeedTap: {}, onRecordTap: {})
    }
    .padding()
    .background(Color.black)
    .preferredColorScheme(.dark)
}
