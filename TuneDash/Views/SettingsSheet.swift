import CoreBluetooth
import SwiftUI
import TuneProtocol

/// Settings: the 123\TUNE+ connection, the demo, the dashboard's look and layout, the
/// gauges, units and recordings, and the debug log. The dashboard opens it with the gear
/// button.
struct SettingsSheet: View {
    @Environment(DashboardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var maxRPM: Double
    @Binding var redline: Double
    @Binding var dialName: String
    /// Closes Settings and starts arranging the dashboard.
    var onArrange: () -> Void = {}
    @AppStorage(DashLook.storageKey) private var look = DashLook.british
    @AppStorage(TemperatureUnit.storageKey) private var temperatureUnit = TemperatureUnit.localDefault
    @AppStorage(SpeedUnit.storageKey) private var speedUnit = SpeedUnit.localDefault
    @Environment(\.openURL) private var openURL
    @State private var confirmingDemo = false
    @State private var confirmingDisconnect = false
    #if TCP_LINK
    @AppStorage("simulator.host") private var host = "localhost"
    @AppStorage("simulator.port") private var port = 12300
    #endif

    var body: some View {
        NavigationStack {
            Form {
                connectionSection

                Section {
                    if BluetoothCentral.isSupported {
                        bluetoothRows
                    } else {
                        #if TCP_LINK
                        Text("Bluetooth isn't available in the iOS Simulator. Connect to tune-sim below, or run the app on an iPhone.")
                            .foregroundStyle(.secondary)
                        #else
                        Text("Bluetooth isn't available in the iOS Simulator. Run the app on an iPhone.")
                            .foregroundStyle(.secondary)
                        #endif
                    }
                } header: {
                    Text(verbatim: "\(TuneBLE.advertisedName) over Bluetooth")
                }

                #if TCP_LINK
                simulatorSection
                #endif

                demoSection

                dashboardSection

                Section {
                    // The sheet covers the dashboard; show the rev counter here, its needle
                    // on the redline, so scale, redline and name changes show as they're made.
                    RevCounterGauge(rpm: redline, maxRPM: maxRPM, redline: redline, peakRPM: 0, isLive: true, dialName: dialName)
                        .frame(height: 190)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .listRowBackground(DashBackground())
                        .accessibilityHidden(true)
                    Stepper(value: $maxRPM, in: 4000...12000, step: 1000) {
                        LabeledContent("Scale", value: "\(Int(maxRPM)) rpm")
                    }
                    Stepper(value: $redline, in: 2000...maxRPM, step: 250) {
                        LabeledContent("Redline", value: "\(Int(redline)) rpm")
                    }
                    LabeledContent("Dial name") {
                        TextField("Dial name", text: $dialName, prompt: Text("None"))
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                    }
                    Picker("Temperature", selection: $temperatureUnit) {
                        ForEach(TemperatureUnit.allCases) { unit in
                            Text(unit.symbol).tag(unit)
                        }
                    }
                } header: {
                    Text("Gauges")
                } footer: {
                    Text("The dial name is printed on the centre of the rev counter, where the maker's name sits on a period instrument. Leave it empty for a plain dial.")
                }

                gpsSection

                Section {
                    NavigationLink {
                        DebugLogView()
                    } label: {
                        Label("Debug log", systemImage: "doc.text.magnifyingglass")
                    }
                }
            }
            .environment(\.dashLook, look)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: maxRPM) {
                redline = min(redline, maxRPM)
            }
            .onChange(of: dialName) {
                if dialName.count > RevCounterGauge.dialNameLimit {
                    dialName = String(dialName.prefix(RevCounterGauge.dialNameLimit))
                }
            }
            .onAppear {
                if BluetoothCentral.isSupported { model.bluetooth.startScan() }
            }
            .onDisappear {
                model.bluetooth.stopScan()
            }
        }
    }

    /// The look of the instruments, and the way into arranging the dashboard.
    private var dashboardSection: some View {
        Section {
            HStack(spacing: 12) {
                ForEach(DashLook.allCases) { option in
                    LookTile(look: option, isSelected: look == option, maxRPM: maxRPM, redline: redline, dialName: dialName) {
                        withAnimation(.easeInOut(duration: 0.25)) { look = option }
                    }
                }
            }
            .padding(.vertical, 6)
            .listRowBackground(DashBackground())
            Button {
                onArrange()
            } label: {
                Label("Arrange dashboard", systemImage: "square.grid.2x2")
            }
        } header: {
            Text("Dashboard")
        } footer: {
            Text("The look is for every instrument, here and in replays. Arrange moves the gauges, changes their size, adds a speedometer or takes gauges away. On the dashboard you can also touch and hold a gauge.")
        }
    }

    /// What TuneDash is connected to, and Disconnect while that's a live car.
    private var connectionSection: some View {
        let summary = model.connectionSummary
        return Section {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle()
                    .fill(summary.color.opacity(summary.isLit ? 1 : 0.5))
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.title)
                    Text(connectionDetail(summary))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            if let target = model.target, !model.isDemo {
                if model.status == .connected {
                    Button("Disconnect", role: .destructive) {
                        confirmingDisconnect = true
                    }
                    .confirmationDialog(
                        "Disconnect \(target.title)?",
                        isPresented: $confirmingDisconnect,
                        titleVisibility: .visible
                    ) {
                        Button("Disconnect", role: .destructive) {
                            model.disconnect()
                            dismiss()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("The gauges stop, and TuneDash won't reconnect by itself. To connect again, choose it in Settings.")
                    }
                } else {
                    // Nothing is connected, so there's nothing to disconnect, only
                    // the reconnect attempts to stop.
                    Button("Stop reconnecting") {
                        model.disconnect()
                    }
                }
            }
        } header: {
            Text("Connection")
        }
    }

    /// The device and the link under the status title, such as `123\TUNE+ ·
    /// Bluetooth · Live data`.
    private func connectionDetail(_ summary: ConnectionSummary) -> String {
        if summary.isDemo { return summary.subtitle }
        guard model.target != nil else { return "Choose your 123\\TUNE+ below, or try the demo" }
        var parts: [String] = []
        if let target = model.target, summary.title != target.title { parts.append(target.title) }
        if let kind = summary.connectionKind { parts.append(kind) }
        parts.append(summary.subtitle)
        return parts.joined(separator: " · ")
    }

    private var demoSection: some View {
        Section {
            if model.isDemo {
                Button("End demo") {
                    model.endDemo()
                    dismiss()
                }
            } else {
                Button {
                    // Don't drop a live car without asking.
                    if model.status == .connected, model.target != nil {
                        confirmingDemo = true
                    } else {
                        model.startDemo()
                        dismiss()
                    }
                } label: {
                    Label("Try the demo", systemImage: "play.circle")
                }
                .confirmationDialog(
                    "Disconnect \(model.target?.title ?? "the car") for the demo?",
                    isPresented: $confirmingDemo,
                    titleVisibility: .visible
                ) {
                    Button("Start demo") {
                        model.startDemo()
                        dismiss()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The gauges will show a simulated engine instead of your car. It reconnects by itself when you end the demo.")
                }
            }
        } header: {
            Text("Demo")
        } footer: {
            if model.isDemo {
                Text("The gauges show a simulated engine, not your car, and Record saves a sample drive instead of your own. Your 123\\TUNE+ stays disconnected until you end the demo, then reconnects by itself. Sample drive route © OpenStreetMap contributors.")
            } else {
                Text("No car at hand? A simulated engine drives the gauges, and Record saves a sample drive, so you can look around. A connected car is disconnected until the demo ends.")
            }
        }
    }

    private var gpsSection: some View {
        Section {
            Picker("Speed unit", selection: $speedUnit) {
                ForEach(SpeedUnit.allCases) { unit in
                    Text(unit.symbol).tag(unit)
                }
            }
            switch model.location.access {
            case .notDetermined:
                Button("Allow location access") {
                    model.location.requestAccess()
                }
            case .denied, .approximate:
                HStack {
                    Label(
                        model.location.access == .denied ? "Location access is off" : "Precise location is off",
                        systemImage: "location.slash"
                    )
                    Spacer()
                    Button("Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.borderless)
                }
            case .allowed:
                EmptyView()
            }
            NavigationLink {
                RecordingsView()
            } label: {
                LabeledContent {
                    if model.recorder.isRecording {
                        Text("Recording").foregroundStyle(.red)
                    } else if !model.recorder.recordings.isEmpty {
                        Text("\(model.recorder.recordings.count)")
                    }
                } label: {
                    Label("Recordings", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
            }
            BodyColourRow()
        } header: {
            Text("Speed and recordings")
        } footer: {
            Text("The speed comes from the iPhone's GPS. Record on the dashboard saves the drive as a GPX file: the track, the speed and the ignition's readings. Recordings stay on your devices, and sync through your iCloud Drive if it's on. When a recording plays back, you see your car's body colour over the dash.")
        }
    }

    #if TCP_LINK
    private var simulatorSection: some View {
        Section {
            TextField("Host", text: $host)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("Port", value: $port, format: .number.grouping(.never))
                .keyboardType(.numberPad)
            Button("Connect to simulator") {
                model.connect(to: .simulator(host: host.trimmingCharacters(in: .whitespaces), port: UInt16(clamping: port)))
                dismiss()
            }
        } header: {
            Text("Mac simulator (tune-sim)")
        } footer: {
            Text("Run `swift run tune-sim` in TuneKit on your Mac. The iOS Simulator reaches it at localhost. From an iPhone, use the Mac's IP address, or Bluetooth above.")
        }
    }
    #endif

    @ViewBuilder
    private var bluetoothRows: some View {
        let central = model.bluetooth
        switch central.state {
        case .poweredOff:
            Label("Bluetooth is off", systemImage: "exclamationmark.triangle")
        case .unauthorized:
            Label("Allow Bluetooth access for TuneDash in Settings", systemImage: "lock")
        case .unsupported:
            Label("This device doesn't support Bluetooth LE", systemImage: "xmark.circle")
        default:
            if central.devices.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(verbatim: "Searching for \(TuneBLE.advertisedName)…")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(central.devices) { device in
                Button {
                    model.connect(to: .bluetooth(id: device.id, name: device.name))
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: device.name)
                                .foregroundStyle(.primary)
                            Text(device.id.uuidString.prefix(8))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if case .bluetooth(let id, _) = model.target, id == device.id {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                        }
                        Image(systemName: "cellularbars", variableValue: signal(device.rssi))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func signal(_ rssi: Int) -> Double {
        min(1, max(0, Double(rssi + 95) / 45))
    }
}

/// One look to choose: a small rev counter drawn in it, its name and a line about it.
private struct LookTile: View {
    let look: DashLook
    let isSelected: Bool
    let maxRPM: Double
    let redline: Double
    let dialName: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                RevCounterGauge(rpm: min(3000, redline), maxRPM: maxRPM, redline: redline, peakRPM: 0, isLive: true, dialName: dialName)
                    .environment(\.dashLook, look)
                    .frame(height: 112)
                VStack(spacing: 2) {
                    Text(look.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(look.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2, reservesSpace: true)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(isSelected ? 0.08 : 0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? Vintage.ivory : Color.white.opacity(0.12), lineWidth: isSelected ? 2 : 1)
            )
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Vintage.ivory, Color.black)
                        .padding(6)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(look.title) look")
        .accessibilityValue(look.detail)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
