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
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var showingSettings = false
    @State private var showingConnection = false
    /// Settings asked for from the connection sheet, opened once that's closed.
    @State private var settingsAfterConnection = false
    @State private var showingRecordings = false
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
                            driveArea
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
                        driveArea
                    }
                }
            }
            .padding()
            // GeometryReader puts its content at the top left. The landscape row is
            // narrower than an iPad screen, so centre it.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(DashBackground())
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(maxRPM: $maxRPM, redline: $redline, dialName: $dialName)
        }
        .sheet(isPresented: $showingConnection, onDismiss: {
            if settingsAfterConnection {
                settingsAfterConnection = false
                showingSettings = true
            }
        }) {
            ConnectionDetailsSheet {
                settingsAfterConnection = true
                showingConnection = false
            }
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
                finishedRecording = nil
                if !model.isDemo, model.location.access == .denied || model.location.access == .approximate {
                    showingLocationOff = true
                } else {
                    model.startRecording()
                }
            },
            onStopTap: {
                withAnimation(.snappy) { finishedRecording = model.stopRecording() }
            }
        )
        .frame(maxWidth: 480)
    }

    /// The drive tile, or for a while after a recording stops, what it saved.
    @ViewBuilder
    private var driveArea: some View {
        if let summary = finishedRecording {
            DriveSummaryCard(
                summary: summary,
                unit: speedUnit,
                onShowRecordings: {
                    finishedRecording = nil
                    showingRecordings = true
                },
                onDismiss: { withAnimation(.snappy) { finishedRecording = nil } }
            )
            .frame(maxWidth: 480)
            .transition(.asymmetric(
                insertion: .scale(scale: 0.96).combined(with: .opacity),
                removal: .opacity
            ))
            .sensoryFeedback(summary.isSaved ? .success : .warning, trigger: summary)
            .task(id: summary) {
                // Leave it up for VoiceOver users, who close it themselves.
                guard !voiceOverEnabled else { return }
                try? await Task.sleep(for: .seconds(8))
                withAnimation(.snappy) {
                    if finishedRecording == summary { finishedRecording = nil }
                }
            }
        } else {
            driveTile
                .transition(.opacity)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                showingConnection = true
            } label: {
                StatusBadge(summary: model.connectionSummary)
            }
            .buttonStyle(.plain)
            // The badge keeps its width; the Recordings button gives way.
            .layoutPriority(1)
            Spacer(minLength: 0)
            // The past drives, named on the button where there's room (a bare map
            // icon was read as a live map), else the icon alone.
            Button {
                showingRecordings = true
            } label: {
                ViewThatFits(in: .horizontal) {
                    Label("Recordings", systemImage: DashboardView.recordingsSymbol)
                        .labelStyle(.titleAndIcon)
                        .font(Vintage.font(.subheadline, size: 15))
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .trimPlate(Capsule())
                    Image(systemName: DashboardView.recordingsSymbol)
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .trimPlate(Circle())
                }
                .foregroundStyle(Vintage.ivory)
            }
            .accessibilityLabel("Recordings")
            .accessibilityHint("Your past drives")
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.title3)
                    .foregroundStyle(Vintage.ivory)
                    .frame(width: 44, height: 44)
                    .trimPlate(Circle())
            }
            .accessibilityLabel("Settings")
            .accessibilityHint("Connection, gauges, units and debug log")
        }
    }

    /// The recordings button's symbol, also on the drive summary's View button.
    static let recordingsSymbol = "clock.arrow.circlepath"

    private var gauge: some View {
        RevCounterGauge(
            rpm: model.live.rpm ?? 0,
            maxRPM: maxRPM,
            redline: redline,
            peakRPM: model.peakRPM,
            isLive: !model.isStale,
            isPeakHeld: model.isPeakHeld,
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
                showingSettings = true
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
                            .foregroundStyle(Vintage.ivory.opacity(model.isPeakHeld ? 0.3 : 0.6))
                    }
                    .buttonStyle(.plain)
                    .opacity(model.peakRPM > 0 ? 1 : 0)
                    .accessibilityHidden(model.peakRPM == 0)
                    .accessibilityLabel(model.isPeakHeld ? "Earlier peak, \(Int(model.peakRPM)) rpm, no live data" : "Peak \(Int(model.peakRPM)) rpm")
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
        // With the engine off the ignition still reports temperature and battery.
        func reading(_ value: Double?, whileEngineOff: Bool = false) -> Double? {
            !model.isStale || (whileEngineOff && model.isEngineOff) ? value : nil
        }
        return HStack(spacing: 12) {
            SmallGauge.temperature(celsius: reading(live.temperature, whileEngineOff: true), unit: temperatureUnit)
            SmallGauge.battery(volts: reading(live.voltage, whileEngineOff: true))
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
