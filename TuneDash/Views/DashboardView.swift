import SwiftUI
import TuneProtocol

struct DashboardView: View {
    @Environment(DashboardModel.self) private var model
    @Environment(NavigationModel.self) private var navigation
    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
    @State private var showingConnection = false
    @State private var showingNavigation = false

    var body: some View {
        GeometryReader { proxy in
            let landscape = proxy.size.width > proxy.size.height * 1.15
            Group {
                if landscape {
                    HStack(spacing: 24) {
                        gauge
                        VStack(spacing: 16) {
                            header
                            if navigation.isActive { nextTurn(compact: true) }
                            Spacer(minLength: 0)
                            // Three across leaves room for the next turn.
                            tiles(columns: navigation.isActive ? 3 : 2)
                            peakButton
                        }
                        .frame(maxWidth: 380)
                    }
                } else {
                    VStack(spacing: 16) {
                        header
                        if navigation.isActive { nextTurn(compact: false) }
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
        .sheet(isPresented: $showingNavigation) {
            NavigationSheet()
        }
        .task { model.start() }
        .onChange(of: keepsScreenOn) {
            UIApplication.shared.isIdleTimerDisabled = keepsScreenOn
        }
    }

    /// Keep the screen on while it works as a dash display.
    private var keepsScreenOn: Bool {
        model.status == .connected || navigation.isUnderway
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
                showingNavigation = true
            } label: {
                Image(systemName: "arrow.triangle.turn.up.right.diamond")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.08), in: .circle)
            }
            .accessibilityLabel("Navigation")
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

    private func nextTurn(compact: Bool) -> some View {
        NextTurnBanner(
            phase: navigation.phase,
            guidance: navigation.guidance,
            destinationName: navigation.destinationName,
            compact: compact,
            onClose: { navigation.stop() }
        )
        .onTapGesture { showingNavigation = true }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens navigation")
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
        .environment(NavigationModel())
        .preferredColorScheme(.dark)
}

#if DEBUG
#Preview("Navigating") {
    DashboardView()
        .environment(DashboardModel())
        .environment(NavigationModel.preview(.guiding, guidance: .sample))
        .preferredColorScheme(.dark)
        .tint(.orange)
}
#endif
