import CoreBluetooth
import SwiftUI
import TuneProtocol

/// Covers the dashboard on every launch until TuneDash is connected. The first
/// time it explains what the app does and how to set it up; after that it shows
/// how the connection to the saved unit is going. Above its buttons it always
/// carries a short reminder not to operate the phone while driving. It offers
/// the demo, for people without a car at hand and for App Review. The latest
/// drives are one tap away, for an iPad or a Mac that's used to watch them
/// rather than to connect.
///
/// The rev counter is the one period piece here; the rest is plain system type
/// on flat cards, so the screen reads quickly.
struct LaunchView: View {
    @Environment(DashboardModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Self.welcomeSeenKey) private var welcomeSeen = false
    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
    @AppStorage("gauge.dialName") private var dialName = RevCounterGauge.defaultDialName
    @State private var showingSettings = false
    @State private var showingGuide = false
    @State private var browsing: Browse?
    /// True once the user went to pick a unit from here. On the first visit, only
    /// such a connection closes this screen by itself, so a unit saved by an
    /// earlier version doesn't whisk the welcome away while it's being read.
    @State private var connectRequested = false
    @State private var appearedAt = Date.now
    @State private var sweepRPM = 0.0
    @State private var sweepLive = false

    /// Called when the dashboard should take over.
    var onFinish: () -> Void

    static let welcomeSeenKey = "launch.welcomeSeen"
    /// So a quick connection doesn't just flash this screen.
    private static let minimumDisplay = 1.8
    private static let recentCount = 3

    /// What the recordings cover shows.
    private enum Browse: Identifiable, Equatable {
        case all
        case drive(Recording)

        var id: URL? {
            switch self {
            case .all: nil
            case .drive(let recording): recording.url
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width > proxy.size.height * 1.15 {
                // The gauge, the name and the driving note on the left, so the
                // buttons on the right leave room for the rest on a phone.
                HStack(spacing: 48) {
                    VStack(spacing: 24) {
                        hero
                            .frame(maxWidth: 340, maxHeight: 340)
                        header
                        drivingNote
                            .frame(maxWidth: 380)
                    }
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack(spacing: 16) {
                        ScrollView {
                            sections
                                .padding(.vertical, 24)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                        .mask(FadingEdges())
                        actions(compact: true)
                            .padding(.bottom, 12)
                    }
                    .frame(maxWidth: 440)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 1040)
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 16) {
                    ScrollView {
                        VStack(spacing: 32) {
                            VStack(spacing: 22) {
                                // Small enough that the status and the start of the
                                // guide fit on the first screen of a 6.1" phone.
                                hero
                                    .frame(maxWidth: min(showsGuide ? 180 : 200, proxy.size.height * (showsGuide ? 0.21 : 0.24)))
                                header
                            }
                            sections
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 28)
                        .padding(.bottom, 12)
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .mask(FadingEdges())
                    actions(compact: false)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                        .frame(maxWidth: 520)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .background(DashBackground())
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(maxRPM: $maxRPM, redline: $redline, dialName: $dialName)
        }
        // Full screen: on an iPad or a Mac, a drive is nicer to watch big.
        .fullScreenCover(item: $browsing) { browse in
            NavigationStack {
                switch browse {
                case .all:
                    RecordingsView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { browsing = nil }
                            }
                        }
                case .drive(let recording):
                    DriveViewer(recording: recording)
                        .toolbar {
                            // Share sits on the right.
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { browsing = nil }
                            }
                        }
                }
            }
        }
        .task {
            model.recorder.reload()
            await sweep()
        }
        .onChange(of: model.status) { finishIfConnected() }
        .onChange(of: showingSettings) { finishIfConnected() }
        .onChange(of: browsing) { finishIfConnected() }
    }

    /// The first time, and on request: what TuneDash does and how to set it up.
    private var showsGuide: Bool { !welcomeSeen || showingGuide }

    // MARK: - Content

    /// The rev counter on a faint pool of light.
    private var hero: some View {
        RevCounterGauge(rpm: sweepRPM, maxRPM: maxRPM, redline: redline, peakRPM: 0, isLive: sweepLive, dialName: dialName)
            .shadow(color: .black.opacity(0.55), radius: 24, y: 14)
            .background {
                Circle()
                    .fill(Vintage.ivory.opacity(0.09))
                    .scaleEffect(1.3)
                    .blur(radius: 48)
            }
            .accessibilityHidden(true)
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text(verbatim: "TuneDash")
                .font(.largeTitle.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Text("The rev counter for your 123\\TUNE+ ignition")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var sections: some View {
        VStack(spacing: 28) {
            if welcomeSeen || model.target != nil {
                statusCard
            }
            recentDrives
            if showsGuide {
                whatItDoes
                setUp
            } else {
                Button {
                    withAnimation { showingGuide = true }
                } label: {
                    Label("How TuneDash works", systemImage: "questionmark.circle")
                }
                .buttonStyle(LaunchButtonStyle(kind: .text))
            }
        }
    }

    /// The latest finished drives, and the way to all of them. Hidden until
    /// there's one.
    @ViewBuilder
    private var recentDrives: some View {
        let recorder = model.recorder
        let drives = recorder.recordings.filter { $0.url != recorder.session?.url }
        if !drives.isEmpty {
            LaunchSection("Recent drives") {
                ForEach(Array(drives.prefix(Self.recentCount).enumerated()), id: \.element.id) { index, recording in
                    if index > 0 {
                        RowDivider()
                    }
                    DriveRow(recording: recording) {
                        browsing = .drive(recording)
                    }
                }
            } accessory: {
                Button {
                    browsing = .all
                } label: {
                    HStack(spacing: 3) {
                        Text("See all")
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                    }
                }
                .buttonStyle(LaunchButtonStyle(kind: .text))
                .accessibilityLabel("All recordings")
                .accessibilityValue(drives.count == 1 ? "1 drive" : "\(drives.count) drives")
            }
        }
    }

    private var whatItDoes: some View {
        LaunchSection("What it does") {
            VStack(alignment: .leading, spacing: 20) {
                GuideRow(
                    title: "Live from your ignition",
                    text: "Engine speed on a period rev counter, with temperature, battery voltage and ignition advance, straight from your 123\\TUNE+ over Bluetooth."
                ) {
                    IconTile(symbol: "gauge.with.needle.fill")
                }
                GuideRow(
                    title: "Speed and drives",
                    text: "Your GPS speed on the dashboard. Record a drive with its engine data and play it back from the driver's seat."
                ) {
                    IconTile(symbol: "point.topleft.down.to.point.bottomright.curvepath")
                }
                GuideRow(
                    title: "Next turn",
                    text: "Pick a destination before you set off, and the next turn of an Apple Maps route shows at the top of the dashboard."
                ) {
                    IconTile(symbol: "arrow.triangle.turn.up.right.diamond.fill")
                }
                GuideRow(
                    title: "Only reads",
                    text: "TuneDash never changes your ignition's curves or settings."
                ) {
                    IconTile(symbol: "lock.shield.fill")
                }
            }
            .padding(16)
        }
    }

    private var setUp: some View {
        LaunchSection(
            "Setting up",
            footer: "No car at hand? Try the demo: a simulated engine drives the gauges, and Record saves a sample drive, so you can look around first."
        ) {
            VStack(alignment: .leading, spacing: 18) {
                GuideRow(text: "Switch on the ignition. The 123\\TUNE+ can only be found while it has power.") {
                    StepNumber(1)
                }
                GuideRow(text: "If the official 123\\TUNE+ app is connected, close it. The ignition usually talks to one app at a time.") {
                    StepNumber(2)
                }
                GuideRow(text: "Tap Connect, allow Bluetooth and pick your unit. From then on TuneDash connects to it by itself whenever you open the app.") {
                    StepNumber(3)
                }
            }
            .padding(16)
        }
    }

    /// One or two lines above the buttons (beside the gauge in landscape), so
    /// it's on screen whatever is scrolled.
    private var drivingNote: some View {
        let icon = Text(Image(systemName: "exclamationmark.triangle.fill"))
            .foregroundStyle(Vintage.amber)
        return Text("\(icon) **Not while driving.** Set TuneDash up before you set off, and leave the buttons to a passenger.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private var statusCard: some View {
        HStack(spacing: 14) {
            IconTile(symbol: statusSymbol, color: statusColor, size: 44)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.variableColor.iterative, isActive: isWaiting && !reduceMotion)
                .animation(.default, value: model.status)
            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle)
                    .font(.headline)
                Text(statusDetail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .card()
        .accessibilityElement(children: .combine)
    }

    private var isWaiting: Bool {
        switch model.status {
        case .connecting, .retrying: true
        case .connected, .disconnected: false
        }
    }

    /// Grey waves when idle, amber ones that run while searching, a green tick.
    private var statusSymbol: String {
        model.status == .connected ? "checkmark" : "dot.radiowaves.left.and.right"
    }

    private var statusColor: Color {
        switch model.status {
        case .disconnected: Color(white: 0.62)
        // Not finding the car at launch is normal (ignition off), so no red here.
        case .connecting, .retrying: Vintage.amber
        case .connected: Vintage.lamp
        }
    }

    private var statusTitle: String {
        let name = model.target?.title ?? TuneBLE.advertisedName
        return switch model.status {
        case .disconnected: model.target == nil ? "No 123\\TUNE+ chosen yet" : "Not connected"
        case .connecting: "Connecting to \(name)…"
        case .retrying: "Looking for \(name)…"
        case .connected: "Connected to \(name)"
        }
    }

    private var statusDetail: String {
        if model.status != .connected, case .bluetooth = model.target {
            // iOS waits silently for Bluetooth, so say why nothing happens.
            switch model.bluetooth.state {
            case .poweredOff: return "Bluetooth is off. Turn it on in Control Centre or Settings."
            case .unauthorized: return "TuneDash isn't allowed to use Bluetooth. Allow it in Settings."
            default: break
            }
        }
        switch model.status {
        case .disconnected:
            return "Switch on the ignition, then tap Connect."
        case .connecting:
            if case .bluetooth = model.target {
                return "The ignition has to be on, with the phone near the car."
            }
            return model.target?.detail ?? ""
        case .retrying(let reason):
            return reason
        case .connected:
            guard model.isStale else { return "Live data arriving" }
            return model.isEngineOff ? "Engine not running: battery and temperature only" : "Waiting for data"
        }
    }

    // MARK: - Actions

    /// Compact, for landscape, puts the demo and "Not now" side by side and
    /// leaves the driving note to the other column.
    private func actions(compact: Bool) -> some View {
        VStack(spacing: 12) {
            if !compact {
                drivingNote
                    .padding(.bottom, 4)
            }
            if model.target == nil {
                Button {
                    connectRequested = true
                    showingSettings = true
                } label: {
                    Text("Connect your 123\\TUNE+")
                }
                .buttonStyle(LaunchButtonStyle(kind: .primary))
                let layout = compact ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 8))
                layout {
                    Button("Try the demo") {
                        model.startDemo()
                        finish()
                    }
                    .buttonStyle(LaunchButtonStyle(kind: .secondary))
                    Button("Not now") { finish() }
                        .buttonStyle(LaunchButtonStyle(kind: .text))
                }
            } else {
                Button("Open the dashboard") { finish() }
                    .buttonStyle(LaunchButtonStyle(kind: model.status == .connected ? .primary : .secondary))
                Button("Try the demo") {
                    model.startDemo()
                    finish()
                }
                .buttonStyle(LaunchButtonStyle(kind: .text))
            }
        }
    }

    private func finish() {
        welcomeSeen = true
        onFinish()
    }

    /// Hands over to the dashboard once connected, unless the user is busy here.
    private func finishIfConnected() {
        guard model.status == .connected, !isBusy, welcomeSeen || connectRequested else { return }
        let wait = max(0, Self.minimumDisplay - Date.now.timeIntervalSince(appearedAt))
        Task {
            try? await Task.sleep(for: .seconds(wait))
            guard model.status == .connected, !isBusy else { return }
            finish()
        }
    }

    /// Picking a unit, watching a drive or reading the guide.
    private var isBusy: Bool {
        showingSettings || browsing != nil || (welcomeSeen && showingGuide)
    }

    /// Needle and shift light run up and back once, like an instrument check.
    private func sweep() async {
        appearedAt = .now
        guard !reduceMotion else { return }
        try? await Task.sleep(for: .milliseconds(350))
        sweepLive = true
        sweepRPM = maxRPM
        try? await Task.sleep(for: .milliseconds(800))
        sweepRPM = 0
        try? await Task.sleep(for: .milliseconds(900))
        sweepLive = false
    }
}

/// Mask that fades scrolled content out at the top and above the buttons.
private struct FadingEdges: View {
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 12)
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 32)
        }
    }
}

private extension View {
    /// A flat, slightly lighter card with a hairline edge.
    func card() -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return background(Color.white.opacity(0.07), in: shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
            .clipShape(shape)
    }
}

/// A heading, an optional link beside it, its content on a card and an
/// optional note under it.
private struct LaunchSection<Content: View, Accessory: View>: View {
    let title: LocalizedStringKey
    var footer: LocalizedStringKey?
    let content: Content
    let accessory: Accessory

    init(
        _ title: LocalizedStringKey, footer: LocalizedStringKey? = nil,
        @ViewBuilder content: () -> Content, @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.footer = footer
        self.content = content()
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                accessory
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

extension LaunchSection where Accessory == EmptyView {
    init(_ title: LocalizedStringKey, footer: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, footer: footer, content: content) { EmptyView() }
    }
}

/// An SF Symbol on a rounded square tinted in its own colour.
private struct IconTile: View {
    let symbol: String
    var color: Color = Vintage.ivory
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct GuideRow<Icon: View>: View {
    var title: LocalizedStringKey?
    let text: LocalizedStringKey
    @ViewBuilder var icon: Icon

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                if let title {
                    Text(title)
                        .font(.headline)
                }
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(title == nil ? HierarchicalShapeStyle.primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Lines a single line of text up with the middle of the icon.
            .padding(.top, title == nil ? 7 : 0)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A step's number in a small circle, as wide as an icon tile.
private struct StepNumber: View {
    let number: Int

    init(_ number: Int) {
        self.number = number
    }

    var body: some View {
        Text(verbatim: "\(number)")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .frame(width: 30, height: 30)
            .background(Color.white.opacity(0.1), in: Circle())
            .frame(width: 36, height: 36)
            .accessibilityLabel("Step \(number)")
    }
}

/// A recent drive: when and where it started, how long it ran and how far it went.
private struct DriveRow: View {
    let recording: Recording
    let action: () -> Void

    @Environment(DashboardModel.self) private var model
    @AppStorage(SpeedUnit.storageKey) private var speedUnit = SpeedUnit.localDefault

    var body: some View {
        let entry = model.recorder.details.entry(for: recording)
        Button(action: action) {
            HStack(spacing: 14) {
                IconTile(symbol: "play.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.title(of: recording.startedAt))
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    HStack(spacing: 5) {
                        Text(verbatim: summary(entry))
                        if !recording.isDownloaded {
                            Image(systemName: "icloud.and.arrow.down")
                                .accessibilityLabel("In iCloud, not downloaded yet")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle())
        .task(id: recording) { model.recorder.details.load(recording) }
    }

    /// `Kochel am See · 12 min · 24.3 km`; only the length until the file has been read.
    private func summary(_ entry: RecordingDetails.Entry?) -> String {
        let place = entry?.place.flatMap { $0.isEmpty ? nil : $0 }
        return [place, Self.length(of: recording), entry?.distance.map(speedUnit.distance(meters:))]
            .compactMap(\.self)
            .joined(separator: " · ")
    }

    /// `Today at 14:30`, `Friday, 5 December at 14:30`.
    private static func title(of date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return String(localized: "\(day(of: date)) at \(time)")
    }

    /// `Today`, `Yesterday`, `Friday, 5 December`, or with the year if it's
    /// from another one.
    private static func day(of date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return String(localized: "Today") }
        if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
        return calendar.isDate(date, equalTo: .now, toGranularity: .year)
            ? date.formatted(.dateTime.weekday(.wide).day().month(.wide))
            : date.formatted(.dateTime.day().month(.wide).year())
    }

    /// `12 min`, or `40 s` for a short one.
    private static func length(of recording: Recording) -> String {
        let length = Duration.seconds(recording.duration.rounded())
        return recording.duration < 60
            ? length.formatted(.units(allowed: [.seconds], width: .abbreviated))
            : length.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

/// A hairline between rows, starting where the text does.
private struct RowDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 1)
            .padding(.leading, 16 + 36 + 14)
    }
}

/// Lights a row up while it's pressed, like a list row.
private struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.08 : 0))
    }
}

/// The launch screen's buttons: a solid ivory capsule for the main action, a
/// translucent one beside it (glass from iOS 26), and plain text for the rest.
private struct LaunchButtonStyle: ButtonStyle {
    enum Kind {
        case primary, secondary, text
    }

    let kind: Kind

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        switch kind {
        case .primary:
            capsule(configuration.label)
                .foregroundStyle(Vintage.ink)
                .background(Vintage.ivory, in: Capsule())
                .scaleEffect(pressed ? 0.97 : 1)
                .opacity(pressed ? 0.85 : 1)
                .animation(.easeOut(duration: 0.15), value: pressed)
        case .secondary:
            if #available(iOS 26, *) {
                capsule(configuration.label)
                    .foregroundStyle(Vintage.ivory)
                    .glassEffect(.regular.interactive(), in: Capsule())
            } else {
                capsule(configuration.label)
                    .foregroundStyle(Vintage.ivory)
                    .background(Color.white.opacity(0.1), in: Capsule())
                    .scaleEffect(pressed ? 0.97 : 1)
                    .opacity(pressed ? 0.75 : 1)
                    .animation(.easeOut(duration: 0.15), value: pressed)
            }
        case .text:
            configuration.label
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.vertical, 6)
                .contentShape(.rect)
                .opacity(pressed ? 0.5 : 1)
        }
    }

    private func capsule(_ label: Configuration.Label) -> some View {
        label
            .font(.headline)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Capsule())
    }
}

#Preview("First launch") {
    LaunchView {}
        .environment(DashboardModel())
        .preferredColorScheme(.dark)
}

#Preview("Landscape", traits: .landscapeLeft) {
    LaunchView {}
        .environment(DashboardModel())
        .preferredColorScheme(.dark)
}
