import SwiftUI
import TuneProtocol

struct DashboardView: View {
    @Environment(DashboardModel.self) private var model
    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
    @AppStorage("gauge.dialName") private var dialName = RevCounterGauge.defaultDialName
    @AppStorage(TemperatureUnit.storageKey) private var temperatureUnit = TemperatureUnit.localDefault
    @AppStorage(SpeedUnit.storageKey) private var speedUnit = SpeedUnit.localDefault
    @Environment(\.openURL) private var openURL
    @State private var showingConnection = false
    @State private var showingRecordings = false
    @State private var confirmingStop = false
    @State private var showingLocationOff = false
    @State private var finishedRecording: DriveRecorder.Summary?

    var body: some View {
        GeometryReader { proxy in
            let landscape = proxy.size.width > proxy.size.height * 1.15
            Group {
                if landscape {
                    HStack(spacing: 24) {
                        gauge
                        VStack(spacing: 16) {
                            header
                            Spacer(minLength: 0)
                            instruments
                            gaugeFooter
                            driveTile
                        }
                        .frame(maxWidth: 380)
                    }
                } else {
                    VStack(spacing: 16) {
                        header
                        Spacer(minLength: 0)
                        gauge
                        gaugeFooter
                        Spacer(minLength: 0)
                        instruments
                        driveTile
                    }
                }
            }
            .padding()
            // GeometryReader puts its content at the top left. The landscape row is
            // narrower than an iPad screen, so centre it.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(DashBackground())
        .sheet(isPresented: $showingConnection) {
            ConnectionSheet(maxRPM: $maxRPM, redline: $redline, dialName: $dialName)
        }
        .sheet(isPresented: $showingRecordings) {
            NavigationStack {
                RecordingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingRecordings = false }
                        }
                    }
            }
        }
        .confirmationDialog("Stop recording?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Stop and save") {
                finishedRecording = model.stopRecording()
            }
        } message: {
            Text(model.recorder.session?.isDemo == true
                ? "The demo saves the sample drive, as far as it got, as a GPX file."
                : "The drive is saved as a GPX file.")
        }
        .alert(
            alertTitle(finishedRecording),
            isPresented: Binding(get: { finishedRecording != nil }, set: { if !$0 { finishedRecording = nil } }),
            presenting: finishedRecording
        ) { summary in
            if summary.isSaved {
                Button("Show recordings") { showingRecordings = true }
            }
            Button("OK", role: .cancel) {}
        } message: { summary in
            Text(summaryText(summary))
        }
        .alert("Location is off for TuneDash", isPresented: $showingLocationOff) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("To show your speed and record drives, TuneDash needs your precise location. Turn on Location and Precise Location in Settings.")
        }
    }

    private var driveTile: some View {
        DriveTile(
            // The demo shows the simulated car's speed, whatever GPS says.
            speed: model.isDemo ? model.demoSpeed : model.location.speed,
            access: model.isDemo ? .allowed : model.location.access,
            unit: speedUnit,
            session: model.recorder.session,
            onSpeedTap: {
                guard !model.isDemo else { return }
                switch model.location.access {
                case .notDetermined: model.location.requestAccess()
                case .denied, .approximate: showingLocationOff = true
                case .allowed: break
                }
            },
            onRecordTap: {
                if model.recorder.isRecording {
                    confirmingStop = true
                } else if !model.isDemo, model.location.access == .denied || model.location.access == .approximate {
                    showingLocationOff = true
                } else {
                    model.startRecording()
                }
            }
        )
        .frame(maxWidth: 480)
    }

    private func alertTitle(_ summary: DriveRecorder.Summary?) -> String {
        if summary?.isDemo == true { return "Demo drive saved" }
        return summary?.isSaved == false ? "Nothing recorded" : "Drive saved"
    }

    private func summaryText(_ summary: DriveRecorder.Summary) -> String {
        guard summary.isSaved else {
            return "No GPS fix arrived while recording, so no file was kept. Try again outdoors, with a clear view of the sky."
        }
        let minutes = Duration.seconds(summary.duration.rounded())
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
        var text = "\(minutes), \(speedUnit.distance(meters: summary.distance)), \(summary.points) points"
        if summary.isDemo {
            text = "The sample drive up the Kesselberg hairpins, with simulated readings, as far as it got: \(text)"
        } else if summary.ignitionPoints == 0 {
            text += ", without ignition data"
        } else if summary.ignitionPoints < summary.points {
            text += ", \(summary.ignitionPoints) of them with ignition data"
        }
        return text + ". Find it under Connection → Recordings, or in the Files app."
    }

    private var header: some View {
        HStack(spacing: 12) {
            StatusBadge(
                status: model.status,
                target: model.target,
                isStale: model.isStale,
                updateRate: model.updateRate,
                firmware: model.firmware
            )
            Spacer(minLength: 0)
            Button {
                showingRecordings = true
            } label: {
                Image(systemName: "map")
                    .font(.title3)
                    .foregroundStyle(Vintage.ivory)
                    .frame(width: 44, height: 44)
                    .trimPlate(Circle())
            }
            .accessibilityLabel("Recordings")
            Button {
                showingConnection = true
            } label: {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.title3)
                    .foregroundStyle(Vintage.ivory)
                    .frame(width: 44, height: 44)
                    .trimPlate(Circle())
            }
            .accessibilityLabel("Connection")
        }
    }

    private var gauge: some View {
        RevCounterGauge(
            rpm: model.live.rpm ?? 0,
            maxRPM: maxRPM,
            redline: redline,
            peakRPM: model.peakRPM,
            isLive: !model.isStale,
            dialName: dialName
        )
        .frame(maxWidth: 520)
        .onTapGesture { model.resetPeak() }
    }

    /// Connect button until a 123\TUNE+ is chosen, then the exact rpm and the peak.
    @ViewBuilder
    private var gaugeFooter: some View {
        if model.target == nil {
            Button {
                showingConnection = true
            } label: {
                Label("Connect to your 123\\TUNE+", systemImage: "bolt.horizontal.circle")
                    .font(Vintage.font(.headline, size: 17))
            }
            .buttonStyle(TrimButtonStyle())
        } else {
            Text(currentRPM)
                .font(Vintage.font(.headline, size: 17))
                .monospacedDigit()
                .foregroundStyle(Vintage.ivory.opacity(model.isStale ? 0.4 : 0.85))
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.12), value: currentRPM)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    Button {
                        model.resetPeak()
                    } label: {
                        Label("Peak \(Int(model.peakRPM).formatted(.number.grouping(.never)))", systemImage: "arrow.counterclockwise")
                            .font(Vintage.font(.footnote, size: 13))
                            .foregroundStyle(Vintage.ivory.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    .opacity(model.peakRPM > 0 ? 1 : 0)
                    .accessibilityHidden(model.peakRPM == 0)
                    .accessibilityLabel("Peak \(Int(model.peakRPM)) rpm")
                    .accessibilityHint("Resets the peak marker")
                }
        }
    }

    private var currentRPM: String {
        guard !model.isStale, let rpm = model.live.rpm else { return "— rpm" }
        return "\(Int(max(rpm, 0)).formatted(.number.grouping(.never))) rpm"
    }

    /// Small gauges for the readings that matter on the road. The ignition also sends
    /// manifold pressure, coil current and tuning mode; those go only into drive
    /// recordings and the debug log.
    private var instruments: some View {
        let live = model.live
        // Without fresh data the needles drop to their stops, like the rev counter.
        func reading(_ value: Double?) -> Double? { model.isStale ? nil : value }
        return HStack(spacing: 12) {
            SmallGauge.temperature(celsius: reading(live.temperature), unit: temperatureUnit)
            SmallGauge.battery(volts: reading(live.voltage))
            SmallGauge.advance(degrees: reading(live.advance))
        }
        .frame(maxWidth: 480)
    }
}

#Preview {
    DashboardView()
        .environment(DashboardModel())
        .preferredColorScheme(.dark)
}
