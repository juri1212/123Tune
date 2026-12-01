import SwiftUI
import TuneProtocol

struct DashboardView: View {
    @Environment(DashboardModel.self) private var model
    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
    @AppStorage(TemperatureUnit.storageKey) private var temperatureUnit = TemperatureUnit.localDefault
    @State private var showingConnection = false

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
                        instruments
                    }
                }
            }
            .padding()
        }
        .background(background)
        .sheet(isPresented: $showingConnection) {
            ConnectionSheet(maxRPM: $maxRPM, redline: $redline)
        }
        .task { model.start() }
        .onChange(of: model.status) {
            // Keep the screen on while it works as a dash display.
            UIApplication.shared.isIdleTimerDisabled = model.status == .connected
        }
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
                    .font(Vintage.font(.headline, size: 17))
            }
            .buttonStyle(TrimButtonStyle())
        } else {
            Button {
                model.resetPeak()
            } label: {
                Label("Peak \(Int(model.peakRPM).formatted(.number.grouping(.never))) rpm", systemImage: "arrow.counterclockwise")
                    .font(Vintage.font(.footnote, size: 13))
                    .foregroundStyle(Vintage.ivory.opacity(0.6))
            }
            .buttonStyle(.plain)
            .opacity(model.peakRPM > 0 ? 1 : 0)
            .accessibilityHint("Resets the peak marker")
        }
    }

    /// Small gauges for the readings that matter on the road. The ignition also sends
    /// manifold pressure, coil current and tuning mode; those only go to the debug log.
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
