import SwiftUI
import TuneDashCore

/// Plate under the small gauges: GPS speed on the left, the Record button on the right.
struct DriveTile: View {
    /// m/s, nil without a fix.
    let speed: Double?
    let access: LocationTracker.Access
    let unit: SpeedUnit
    let session: DriveRecorder.Session?
    var onSpeedTap: () -> Void
    /// Starts a recording.
    var onRecordTap: () -> Void
    /// Stops the running recording, after the tile asked to confirm.
    var onStopTap: () -> Void = {}
    /// What the last recording saved, shown over the tile until dismissed.
    var summary: DriveRecorder.Summary? = nil
    var onShowRecordings: () -> Void = {}
    var onDismissSummary: () -> Void = {}

    /// The tile turns into a Cancel / Stop choice for a few seconds after a tap on a
    /// running recording, so a stray touch on the road doesn't end the drive.
    @State private var confirmingStop = false
    /// Swallows the rest of a double tap: each tap that changes the tile
    /// locks Record, Cancel and Stop for a moment, so a quick second tap can't
    /// open the Stop confirmation or hit Stop by mistake.
    @State private var tapGuard = TapGuard()

    /// Below this, GPS jitter would show a parked car moving.
    private static let standstill = 0.5

    var body: some View {
        // The confirmation lies over the readout and the Record button, which keep
        // their place, so the tile never changes height and the dashboard stays put.
        HStack(spacing: 12) {
            speedReadout
            recordButton
        }
        .opacity(isCovered ? 0 : 1)
        .accessibilityHidden(isCovered)
        .allowsHitTesting(!isCovered)
        .overlay {
            if showingConfirmation {
                stopConfirmation
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            } else if let summary {
                DriveSummaryCard(
                    summary: summary, unit: unit,
                    onShowRecordings: onShowRecordings, onDismiss: onDismissSummary
                )
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.96).combined(with: .opacity),
                    removal: .opacity
                ))
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .trimPlate(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(.snappy(duration: 0.25), value: confirmingStop)
        .sensoryFeedback(.warning, trigger: confirmingStop) { _, new in new }
        // Felt at once, before the timer has anything to show.
        .sensoryFeedback(.start, trigger: session != nil) { _, new in new }
        .sensoryFeedback(.warning, trigger: session?.hasNoFix == true) { _, new in new }
        .task(id: confirmingStop) {
            guard confirmingStop else { return }
            try? await Task.sleep(for: .seconds(4))
            confirmingStop = false
        }
        .onChange(of: session == nil) { _, stopped in
            // Also when it changed elsewhere, such as the demo ending.
            tapGuard.arm(at: .now)
            if stopped { confirmingStop = false }
        }
    }

    private var showingConfirmation: Bool { confirmingStop && session != nil }
    private var isCovered: Bool { showingConfirmation || summary != nil }

    private var stopConfirmation: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("STOP RECORDING?")
                    .font(Vintage.font(.caption, size: 11))
                    .tracking(1.2)
                    .foregroundStyle(Vintage.ivory.opacity(0.55))
                Text(stopDetail)
                    .font(Vintage.font(.footnote, size: 13))
                    .foregroundStyle(Vintage.ivory.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button {
                guard tapGuard.accept(at: .now) else { return }
                confirmingStop = false
            } label: {
                Text("Cancel")
                    .font(Vintage.font(.subheadline, size: 15))
                    .foregroundStyle(Vintage.ivory)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .trimPlate(Capsule(), lineWidth: 2)
                    .contentShape(Capsule())
            }
            .buttonStyle(PressFeedbackStyle())
            .accessibilityLabel("Cancel")
            .accessibilityHint("Goes on recording")

            Button {
                guard tapGuard.accept(at: .now) else { return }
                confirmingStop = false
                onStopTap()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "stop.fill")
                        .font(.caption)
                    Text("Stop")
                        .font(Vintage.font(.subheadline, size: 15))
                }
                .foregroundStyle(Vintage.ivory)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Capsule().fill(LinearGradient(
                    colors: [Vintage.ruby.opacity(0.9), Vintage.ruby.opacity(0.55)],
                    startPoint: .top, endPoint: .bottom
                )))
                .overlay(Capsule().strokeBorder(Vintage.trim, lineWidth: 2))
                .shadow(color: Vintage.ruby.opacity(0.45), radius: 8)
                .contentShape(Capsule())
            }
            .buttonStyle(PressFeedbackStyle())
            .accessibilityLabel("Stop and save")
        }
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
        Button {
            guard tapGuard.accept(at: .now) else { return }
            if session == nil { onRecordTap() } else { confirmingStop = true }
        } label: {
            HStack(spacing: 8) {
                Jewel(color: Vintage.ruby, lit: session != nil)
                    .frame(width: 16, height: 16)
                if let session {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(session.startedAt, style: .timer)
                            .font(Vintage.font(.subheadline, size: 15))
                            .monospacedDigit()
                            .foregroundStyle(Vintage.ivory)
                        Label {
                            Text(recordingDetail(session))
                        } icon: {
                            if session.hasNoFix && !session.isDemo {
                                Image(systemName: "location.slash.fill")
                            }
                        }
                        .labelStyle(.titleAndIcon)
                        .font(Vintage.font(.caption, size: 11))
                        .foregroundStyle(session.hasNoFix && !session.isDemo ? Vintage.amber : Vintage.ivory.opacity(0.6))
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
        .buttonStyle(PressFeedbackStyle())
        .accessibilityLabel(session == nil ? "Record drive" : "Stop recording")
    }

    /// Distance so far, or why there's none. After a while without a fix it says
    /// so, and whether the ignition's readings are still being kept.
    private func recordingDetail(_ session: DriveRecorder.Session) -> String {
        if session.isDemo { return "Demo drive" }
        if session.hasNoFix { return session.samples > 0 ? "No GPS · engine data only" : "No GPS fix" }
        return session.points == 0 ? "Waiting for GPS" : unit.distance(meters: session.distance)
    }

    /// What Stop will keep.
    private var stopDetail: String {
        guard let session else { return "" }
        if session.isDemo { return "Saves the drive so far" }
        if session.points > 0 { return "Saves the drive" }
        if session.samples > 0 { return "Saves engine data, no GPS track" }
        return "Nothing to save yet"
    }
}

/// Shrinks and brightens a button while the finger is on it, so a tap shows
/// at once, even before what it starts has anything to show.
private struct PressFeedbackStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? 0.12 : 0)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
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
            speed: nil, access: .allowed, unit: .kilometersPerHour,
            session: .init(url: URL(filePath: "/tmp/a.gpx"), startedAt: .now - 95, samples: 80, hasNoFix: true),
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

#Preview("Summary") {
    VStack {
        DriveTile(
            speed: 0, access: .allowed, unit: .kilometersPerHour, session: nil,
            onSpeedTap: {}, onRecordTap: {},
            summary: .init(fileName: "a.gpx", duration: 1834, distance: 23_400, points: 1800, ignitionPoints: 1800)
        )
        DriveTile(
            speed: 0, access: .allowed, unit: .kilometersPerHour, session: nil,
            onSpeedTap: {}, onRecordTap: {},
            summary: .init(fileName: "a.gpx", duration: 412, distance: 0, points: 0, ignitionPoints: 0, samples: 405)
        )
        DriveTile(
            speed: 0, access: .allowed, unit: .kilometersPerHour, session: nil,
            onSpeedTap: {}, onRecordTap: {},
            summary: .init(fileName: "a.gpx", duration: 38, distance: 0, points: 0, ignitionPoints: 0)
        )
        DriveTile(speed: 0, access: .allowed, unit: .kilometersPerHour, session: nil, onSpeedTap: {}, onRecordTap: {})
    }
    .padding()
    .background(Color.black)
    .preferredColorScheme(.dark)
}
