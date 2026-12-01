import SwiftUI
import TuneProtocol

struct DashboardView: View {
    @Environment(DashboardModel.self) private var model
    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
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
                            tiles(columns: 3)
                            peakButton
                        }
                        .frame(maxWidth: 380)
                    }
                } else {
                    VStack(spacing: 16) {
                        header
                        Spacer(minLength: 0)
                        gauge
                        peakButton
                        Spacer(minLength: 0)
                        tiles(columns: 3)
                    }
                }
            }
            .padding()
        }
        .background(background)
        .sheet(isPresented: $showingConnection) {
            ConnectionSheet(maxRPM: $maxRPM, redline: $redline)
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
            Text("The drive is saved as a GPX file.")
        }
        .alert(
            finishedRecording?.isSaved == false ? "Nothing recorded" : "Drive saved",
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
        .task { model.start() }
        .onChange(of: model.keepsScreenOn) {
            // Keep the screen on while it works as a dash display or records a drive.
            UIApplication.shared.isIdleTimerDisabled = model.keepsScreenOn
        }
    }

    private var driveTile: some View {
        DriveTile(
            speed: model.location.speed,
            access: model.location.access,
            unit: speedUnit,
            session: model.recorder.session,
            onSpeedTap: {
                switch model.location.access {
                case .notDetermined: model.location.requestAccess()
                case .denied, .approximate: showingLocationOff = true
                case .allowed: break
                }
            },
            onRecordTap: {
                if model.recorder.isRecording {
                    confirmingStop = true
                } else if model.location.access == .denied || model.location.access == .approximate {
                    showingLocationOff = true
                } else {
                    model.startRecording()
                }
            }
        )
    }

    private func summaryText(_ summary: DriveRecorder.Summary) -> String {
        guard summary.isSaved else {
            return "No GPS fix arrived while recording, so no file was kept. Try again outdoors, with a clear view of the sky."
        }
        let minutes = Duration.seconds(summary.duration.rounded())
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
        var text = "\(minutes), \(speedUnit.distance(meters: summary.distance)), \(summary.points) points"
        if summary.ignitionPoints == 0 {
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
                showingConnection = true
            } label: {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.08), in: .circle)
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
            isLive: !model.isStale
        )
        .frame(maxWidth: 520)
        .onTapGesture { model.resetPeak() }
    }

    @ViewBuilder
    private var peakButton: some View {
        if model.target == nil {
            Button {
                showingConnection = true
            } label: {
                Label("Connect to your 123\\TUNE+", systemImage: "bolt.horizontal.circle")
                    .font(.headline)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
        } else {
            Button {
                model.resetPeak()
            } label: {
                Label("Peak \(Int(model.peakRPM).formatted(.number.grouping(.never))) rpm", systemImage: "arrow.counterclockwise")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(model.peakRPM > 0 ? 1 : 0)
            .accessibilityHint("Resets the peak marker")
        }
    }

    private func tiles(columns: Int) -> some View {
        VStack(spacing: 10) {
            driveTile
            readouts(columns: columns)
        }
    }

    private func readouts(columns: Int) -> some View {
        let live = model.live
        let dimmed = model.isStale
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
            MetricTile(title: "Advance", systemImage: "dial.medium", value: format(live.advance, "%.1f"), unit: "°", dimmed: dimmed)
            MetricTile(title: "Manifold", systemImage: "gauge.with.dots.needle.33percent", value: format(live.manifoldPressure, "%.0f"), unit: "kPa", dimmed: dimmed)
            MetricTile(title: "Temp", systemImage: "thermometer.medium", value: format(live.temperature, "%.0f"), unit: "°C", dimmed: dimmed)
            MetricTile(title: "Battery", systemImage: "minus.plus.batteryblock", value: format(live.voltage, "%.1f"), unit: "V", dimmed: dimmed)
            MetricTile(title: "Coil", systemImage: "bolt", value: format(live.coilCurrent, "%.1f"), unit: "A", dimmed: dimmed)
            MetricTile(
                title: "Tuning",
                systemImage: "slider.horizontal.3",
                value: live.tuningMode.map { $0 ? "On" : "Off" } ?? "—",
                unit: "",
                tint: live.tuningMode == true ? .orange : .white,
                dimmed: dimmed
            )
        }
    }

    private func format(_ value: Double?, _ format: String) -> String {
        value.map { String(format: format, $0) } ?? "—"
    }

    private var background: some View {
        RadialGradient(
            colors: [Color(red: 0.09, green: 0.09, blue: 0.11), Color(red: 0.02, green: 0.02, blue: 0.03)],
            center: .center, startRadius: 0, endRadius: 700
        )
        .ignoresSafeArea()
    }
}

#Preview {
    DashboardView()
        .environment(DashboardModel())
        .preferredColorScheme(.dark)
}
