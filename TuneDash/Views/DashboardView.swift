import SwiftUI
import TuneDashCore
import TuneProtocol

/// The live dashboard: the status and buttons on top, the next turn under them while a
/// route is active, then the elements of the user's `DashLayout` in rows (see `DashGrid`).
///
/// Touching and holding a gauge, or *Arrange dashboard* in Settings, starts arranging, as
/// on the Home Screen: the elements rock, can be dragged to another place, resized with
/// the button on their rim and taken away with the minus; the bar on top adds them back,
/// switches the look and offers ready-made layouts.
struct DashboardView: View {
    @Environment(DashboardModel.self) private var model
    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
    @AppStorage("gauge.dialName") private var dialName = RevCounterGauge.defaultDialName
    @AppStorage(TemperatureUnit.storageKey) private var temperatureUnit = TemperatureUnit.localDefault
    @AppStorage(SpeedUnit.storageKey) private var speedUnit = SpeedUnit.localDefault
    @AppStorage(DashLayout.storageKey) private var layout = DashLayout.standard
    @AppStorage(DashLook.storageKey) private var look = DashLook.british
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingSettings = false
    @State private var showingConnection = false
    /// Settings asked for from the connection sheet, opened once that's closed.
    @State private var settingsAfterConnection = false
    /// Arranging asked for from Settings, started once the sheet is closed.
    @State private var arrangeAfterSettings = false
    @State private var showingRecordings = false
    @State private var showingNavigation = false
    @State private var showingLocationOff = false
    @State private var finishedRecording: DriveRecorder.Summary?
    @State private var isArranging = false
    @State private var showingArrangeHint = false
    /// Where each element is, in the grid's coordinate space, for dragging.
    @State private var frames: [DashElement: CGRect] = [:]
    @State private var drag: Drag?
    /// Counts the places a dragged element moved, for a tick each time.
    @State private var moves = 0

    /// The grid's coordinate space, which drags and element frames are measured in.
    nonisolated private static let spaceName = "dashboard"
    private static var space: NamedCoordinateSpace { .named(spaceName) }

    /// The element being dragged.
    private struct Drag: Equatable {
        var element: DashElement
        /// The finger, in the grid's coordinate space.
        var location: CGPoint
        /// From the element's centre to the finger when it was picked up.
        var grab: CGSize
        /// The element it last swapped places with, until the finger leaves that one.
        /// Without it, a small gauge dragged over a large one would swap back and forth.
        var swapped: DashElement?
    }

    /// The grid's subviews after the header.
    private enum Slot: Identifiable {
        case item(DashItem)
        /// The Connect button, when there's no rpm readout to hold it.
        case connect

        var id: String {
            switch self {
            case .item(let item): item.element.rawValue
            case .connect: "connect"
            }
        }
    }

    private var slots: [Slot] {
        var slots = layout.items.map(Slot.item)
        if model.target == nil, !layout.contains(.rpmReadout), !isArranging {
            slots.insert(.connect, at: 0)
        }
        return slots
    }

    private var navigation: NavigationModel { model.navigation }

    var body: some View {
        DashGrid(spacing: Self.spacing) {
            Group {
                if isArranging { arrangeBar } else { top }
            }
            .dashGridSlot(.header)

            ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                switch slot {
                case .item(let item):
                    element(item.element)
                        .modifier(ArrangeHandles(
                            item: item,
                            isArranging: isArranging,
                            isLifted: drag?.element == item.element,
                            seed: index,
                            space: Self.space,
                            onDrag: { dragChanged(item.element, $0) },
                            onDrop: { drop() },
                            onRemove: { withAnimation(.snappy) { layout.remove(item.element) } },
                            onResize: { size in withAnimation(.snappy) { layout.setSize(size, of: item.element) } },
                            onMove: { offset in withAnimation(.snappy) { layout.move(item.element, by: offset) } }
                        ))
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.spaceName)) } action: { frames[item.element] = $0 }
                        .dashGridSlot(.item(item.element.isGauge ? .gauge(item.size) : .row))
                case .connect:
                    connectButton
                        .dashGridSlot(.item(.row))
                }
            }
        }
        .coordinateSpace(Self.space)
        .animation(.snappy, value: navigation.isActive)
        .overlay { lifted }
        .overlay(alignment: .bottom) { arrangeHint }
        .task(id: showingArrangeHint) {
            guard showingArrangeHint else { return }
            try? await Task.sleep(for: .seconds(4))
            withAnimation(.easeOut) { showingArrangeHint = false }
        }
        .padding()
        .background(DashBackground())
        .sensoryFeedback(.selection, trigger: moves)
        .onChange(of: showsGForce, initial: true) { model.showsGForce = showsGForce }
        .onDisappear { model.showsGForce = false }
        .sensoryFeedback(.impact(weight: .medium), trigger: isArranging) { _, new in new }
        .sheet(isPresented: $showingSettings, onDismiss: {
            if arrangeAfterSettings {
                arrangeAfterSettings = false
                startArranging()
            }
        }) {
            SettingsSheet(maxRPM: $maxRPM, redline: $redline, dialName: $dialName) {
                arrangeAfterSettings = true
                showingSettings = false
            }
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
        .sheet(isPresented: $showingNavigation) {
            NavigationSheet()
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
        #if DEBUG
        .onAppear { showDebugScreen() }
        .fullScreenCover(item: $debugReplay) { recording in
            NavigationStack { DriveViewer(recording: recording) }
        }
        #endif
    }

    #if DEBUG
    @State private var debugReplay: Recording?

    /// Opens the screen asked for with a launch argument.
    private func showDebugScreen() {
        switch DebugStart.screen {
        case .arrange: startArranging()
        case .connection: showingConnection = true
        case .settings: showingSettings = true
        case .navigation: showingNavigation = true
        case .recordings: showingRecordings = DebugStart.recording(in: model.recorder) != nil
        case .replay: debugReplay = DebugStart.recording(in: model.recorder)
        case .dashboard, nil: break
        }
    }
    #endif

    // MARK: - Elements

    @ViewBuilder
    private func element(_ element: DashElement) -> some View {
        switch element {
        case .revCounter: revCounter
        case .rpmReadout: gaugeFooter
        case .speedometer: speedometer
        case .gForce: gForceGauge
        case .temperature: SmallGauge.temperature(celsius: reading(model.live.temperature, whileEngineOff: true), unit: temperatureUnit).arrangeOnHold(start: startArranging)
        case .battery: SmallGauge.battery(volts: reading(model.live.voltage, whileEngineOff: true)).arrangeOnHold(start: startArranging)
        case .advance: SmallGauge.advance(degrees: reading(model.live.advance)).arrangeOnHold(start: startArranging)
        case .driveTile: driveTile
        }
    }

    /// The small gauges' readings. Without fresh data the needles drop to their stops, like
    /// the rev counter's. With the engine off the ignition still reports temperature and
    /// battery. The ignition also sends manifold pressure, coil current and tuning mode;
    /// those go only into drive recordings and the debug log.
    private func reading(_ value: Double?, whileEngineOff: Bool = false) -> Double? {
        !model.isStale || (whileEngineOff && model.isEngineOff) ? value : nil
    }

    private var revCounter: some View {
        RevCounterGauge(
            rpm: model.live.rpm ?? 0,
            maxRPM: maxRPM,
            redline: redline,
            peakRPM: model.peakRPM,
            isLive: !model.isStale,
            isPeakHeld: model.isPeakHeld,
            dialName: dialName
        )
        .onTapGesture { model.resetPeak() }
        .arrangeOnHold(start: startArranging)
    }

    /// The motion sensors' g-forces; tap to clear the peaks.
    private var gForceGauge: some View {
        GForceGauge(reading: model.gForce, peaks: model.gForcePeaks, status: model.gForceStatus)
            .onTapGesture { model.resetGForcePeaks() }
            .accessibilityAction(named: "Reset peaks") { model.resetGForcePeaks() }
            .arrangeOnHold(start: startArranging)
    }

    /// The motion sensors run for the G-force gauge while it's on the dashboard and the
    /// app is in front.
    private var showsGForce: Bool {
        layout.contains(.gForce) && scenePhase == .active
    }

    /// GPS speed, and the running recording's distance on the trip meter.
    private var speedometer: some View {
        SpeedometerGauge(
            speed: speed,
            unit: speedUnit,
            trip: model.recorder.session?.distance ?? 0,
            odometer: nil,
            ignitionLamp: model.isEngineOff,
            dialName: dialName
        )
        .onTapGesture { askForLocation() }
        .arrangeOnHold(start: startArranging)
    }

    /// The speed to show in m/s: the simulated car's in the demo, else GPS, nil without
    /// a fix or location access. A standing car shows 0.
    private var speed: Double? {
        let speed = model.isDemo ? model.demoSpeed : model.location.speed
        guard model.isDemo || model.location.access == .allowed, let speed else { return nil }
        return speed < DriveTile.standstill ? 0 : speed
    }

    private func askForLocation() {
        guard !model.isDemo else { return }
        switch model.location.access {
        case .notDetermined: model.location.requestAccess()
        case .denied, .approximate: showingLocationOff = true
        case .allowed: break
        }
    }

    private var driveTile: some View {
        DriveTile(
            // The demo shows the simulated car's speed, whatever GPS says.
            speed: model.isDemo ? model.demoSpeed : model.location.speed,
            access: model.isDemo ? .allowed : model.location.access,
            unit: speedUnit,
            session: model.recorder.session,
            onSpeedTap: askForLocation,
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
            },
            summary: finishedRecording,
            onShowRecordings: {
                finishedRecording = nil
                showingRecordings = true
            },
            onDismissSummary: { withAnimation(.snappy) { finishedRecording = nil } }
        )
        .sensoryFeedback(trigger: finishedRecording) { _, new in
            new.map { $0.isSaved ? .success : .warning }
        }
        .task(id: finishedRecording) {
            // Leave it up for VoiceOver users, who close it themselves.
            guard let summary = finishedRecording, !voiceOverEnabled else { return }
            try? await Task.sleep(for: .seconds(8))
            withAnimation(.snappy) {
                if finishedRecording == summary { finishedRecording = nil }
            }
        }
    }

    /// Connect button until a 123\TUNE+ is chosen, then the exact rpm and the peak.
    @ViewBuilder
    private var gaugeFooter: some View {
        if model.target == nil {
            connectButton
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

    private var connectButton: some View {
        Button {
            showingSettings = true
        } label: {
            Label("Connect to your 123\\TUNE+", systemImage: "bolt.horizontal.circle")
                .font(Vintage.font(.headline, size: 17))
        }
        .buttonStyle(TrimButtonStyle())
        .frame(maxWidth: .infinity)
    }

    private var currentRPM: String {
        guard !model.isStale, let rpm = model.live.rpm else { return "— rpm" }
        return "\(Int(max(rpm, 0)).formatted(.number.grouping(.never))) rpm"
    }

    // MARK: - Header

    private static let spacing: CGFloat = 16

    /// The header, and the next turn under it while a route is active. Both go in the
    /// grid's header slot: across the top upright, over the right-hand column on its side.
    private var top: some View {
        VStack(spacing: Self.spacing) {
            header
            if navigation.isActive {
                NextTurnBanner(
                    phase: navigation.phase,
                    guidance: navigation.guidance,
                    destinationName: navigation.destinationName,
                    onOpen: { showingNavigation = true },
                    onClose: { navigation.stop() }
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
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
                showingNavigation = true
            } label: {
                Image(systemName: "arrow.triangle.turn.up.right.diamond")
                    .font(.title3)
                    .foregroundStyle(Vintage.ivory)
                    .frame(width: 44, height: 44)
                    .trimPlate(Circle())
            }
            .accessibilityLabel("Navigation")
            .accessibilityHint("Shows the next turn of a route on the dashboard")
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
            .accessibilityHint("Connection, dashboard, gauges, units and debug log")
        }
    }

    /// The recordings button's symbol, also on the drive summary's View button.
    static let recordingsSymbol = "clock.arrow.circlepath"

    // MARK: - Arranging

    /// Replaces the header while arranging: add an element, the look, ready-made layouts
    /// and Done.
    private var arrangeBar: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(layout.hidden) { element in
                    Button {
                        withAnimation(.snappy) { layout.add(element) }
                    } label: {
                        Label(element.title, systemImage: element.symbol)
                    }
                }
            } label: {
                plateIcon("plus")
            }
            .disabled(layout.hidden.isEmpty)
            .opacity(layout.hidden.isEmpty ? 0.4 : 1)
            .accessibilityLabel("Add")
            .accessibilityHint("Adds a gauge or readout that isn't shown")

            Menu {
                Picker("Look", selection: $look.animation(.easeInOut(duration: 0.3))) {
                    ForEach(DashLook.allCases) { look in
                        Text(look.title).tag(look)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                plateIcon("paintpalette")
            }
            .accessibilityLabel("Look")
            .accessibilityValue(look.title)

            Menu {
                Section("Layouts") {
                    Button("Standard") { apply(.standard) }
                    Button("Rev counter and speedometer") { apply(.twinDials) }
                }
            } label: {
                plateIcon("square.grid.2x2")
            }
            .accessibilityLabel("Layouts")

            Spacer(minLength: 0)

            Button("Done") { stopArranging() }
                .font(Vintage.font(.headline, size: 17))
                .buttonStyle(TrimButtonStyle(prominent: true))
        }
        .frame(minHeight: 44)
    }

    private func plateIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.title3)
            .foregroundStyle(Vintage.ivory)
            .frame(width: 44, height: 44)
            .trimPlate(Circle())
    }

    /// Says how arranging works, for a few seconds after it starts.
    @ViewBuilder
    private var arrangeHint: some View {
        if showingArrangeHint {
            Text("Drag to move · Tap the size to change it")
                .font(Vintage.font(.footnote, size: 13))
                .foregroundStyle(Vintage.ivory)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(.black.opacity(0.75)))
                .overlay(Capsule().strokeBorder(Vintage.ivory.opacity(0.2)))
                .padding(.bottom, 4)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func startArranging() {
        guard !isArranging else { return }
        withAnimation(.snappy) {
            isArranging = true
            showingArrangeHint = true
        }
    }

    private func stopArranging() {
        withAnimation(.snappy) {
            drag = nil
            isArranging = false
            showingArrangeHint = false
        }
    }

    private func apply(_ preset: DashLayout) {
        withAnimation(.snappy) { layout = preset }
    }

    /// Follows the finger, and moves the element into the place of whichever other element
    /// the finger is over.
    private func dragChanged(_ element: DashElement, _ value: DragGesture.Value) {
        if drag?.element != element {
            let frame = frames[element] ?? CGRect(origin: value.startLocation, size: .zero)
            drag = Drag(
                element: element, location: value.location,
                grab: CGSize(width: value.startLocation.x - frame.midX, height: value.startLocation.y - frame.midY)
            )
        }
        drag?.location = value.location
        let target = layout.items.first {
            $0.element != element && frames[$0.element]?.contains(value.location) == true
        }?.element
        guard let target else {
            drag?.swapped = nil
            return
        }
        guard target != drag?.swapped, let to = layout.index(of: target) else { return }
        withAnimation(.snappy(duration: 0.3)) { layout.move(element, to: to) }
        drag?.swapped = target
        moves += 1
    }

    /// Settles the dragged element into its place.
    private func drop() {
        guard let drag, let frame = frames[drag.element] else {
            self.drag = nil
            return
        }
        let home = CGPoint(x: frame.midX + drag.grab.width, y: frame.midY + drag.grab.height)
        withAnimation(.snappy(duration: 0.22)) {
            self.drag?.location = home
        } completion: {
            if self.drag?.element == drag.element { self.drag = nil }
        }
    }

    /// The dragged element, under the finger.
    @ViewBuilder
    private var lifted: some View {
        if let drag, let frame = frames[drag.element] {
            element(drag.element)
                .frame(width: frame.width, height: frame.height)
                .scaleEffect(1.05)
                .shadow(color: .black.opacity(0.65), radius: 18, y: 10)
                .position(x: drag.location.x - drag.grab.width, y: drag.location.y - drag.grab.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.identity)
        }
    }
}

private extension View {
    /// Touch and hold starts arranging, as on the Home Screen. Only on gauges: on the drive
    /// tile, a long press on Record would start a recording too.
    func arrangeOnHold(start: @escaping () -> Void) -> some View {
        onLongPressGesture(minimumDuration: 0.6, perform: start)
            .accessibilityAction(named: "Arrange dashboard", start)
    }
}

#Preview {
    DashboardView()
        .environment(DashboardModel())
        .preferredColorScheme(.dark)
}

#if DEBUG
#Preview("Navigating") {
    let model = DashboardModel()
    let _ = model.navigation.showForPreview(.guiding, guidance: .sample)
    DashboardView()
        .environment(model)
        .preferredColorScheme(.dark)
}
#endif
