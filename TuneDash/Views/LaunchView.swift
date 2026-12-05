import CoreBluetooth
import SwiftUI
import TuneProtocol

/// Covers the dashboard on every launch until TuneDash is connected. The first
/// time it explains what the app does and how to set it up; after that it shows
/// how the connection to the saved unit is going. It always carries the reminder
/// not to operate the phone while driving, and offers the demo, for people without
/// a car at hand and for App Review. The latest drives are one tap away, for an
/// iPad or a Mac that's used to watch them rather than to connect.
struct LaunchView: View {
    @Environment(DashboardModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(Self.welcomeSeenKey) private var welcomeSeen = false
    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
    @AppStorage("gauge.dialName") private var dialName = RevCounterGauge.defaultDialName
    @State private var showingConnection = false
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
                HStack(spacing: 32) {
                    hero
                        .frame(maxWidth: 360, maxHeight: 360)
                        .frame(maxHeight: .infinity)
                    VStack(spacing: 12) {
                        ScrollView {
                            content
                                .padding(.vertical, 20)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .mask(FadingEdges())
                        actions(compact: true)
                            .padding(.bottom, 8)
                    }
                    .frame(maxWidth: 460)
                }
                .padding(.horizontal)
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 12) {
                    ScrollView {
                        VStack(spacing: 24) {
                            // Small enough that the status and the driving hint fit
                            // on the first screen of a 6.1" phone.
                            hero
                                .frame(maxWidth: min(showsGuide ? 190 : 260, proxy.size.height * (showsGuide ? 0.22 : 0.26)))
                            content
                        }
                        .padding(.horizontal)
                        .padding(.top, 20)
                        .padding(.bottom, 8)
                        .frame(maxWidth: 540)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .mask(FadingEdges())
                    actions(compact: false)
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                        .frame(maxWidth: 540)
                }
            }
        }
        .background(DashBackground())
        .sheet(isPresented: $showingConnection) {
            ConnectionSheet(maxRPM: $maxRPM, redline: $redline, dialName: $dialName)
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
        .onChange(of: showingConnection) { finishIfConnected() }
        .onChange(of: browsing) { finishIfConnected() }
    }

    /// The first time, and on request: what TuneDash does and how to set it up.
    private var showsGuide: Bool { !welcomeSeen || showingGuide }

    // MARK: - Content

    private var hero: some View {
        RevCounterGauge(rpm: sweepRPM, maxRPM: maxRPM, redline: redline, peakRPM: 0, isLive: sweepLive, dialName: dialName)
            .accessibilityHidden(true)
    }

    private var content: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text(verbatim: "TuneDash")
                    .font(Vintage.font(.largeTitle, size: 34))
                    .foregroundStyle(Vintage.ivory)
                    .accessibilityAddTraits(.isHeader)
                Text("The rev counter for your 123\\TUNE+ ignition")
                    .font(Vintage.font(.subheadline, size: 15))
                    .foregroundStyle(Vintage.ivory.opacity(0.6))
                    .multilineTextAlignment(.center)
            }
            if welcomeSeen || model.target != nil {
                statusPlate
            }
            // An iPad or a Mac is mostly for watching drives, so they come first
            // there. On a phone, the driving hint stays on the first screen.
            if sizeClass == .regular {
                recentDrives
            }
            if showsGuide {
                whatItDoes
                setUp
            }
            safetyPlate
            if sizeClass != .regular {
                recentDrives
            }
            if !showsGuide {
                Button {
                    withAnimation { showingGuide = true }
                } label: {
                    Label("How TuneDash works", systemImage: "questionmark.circle")
                        .font(Vintage.font(.subheadline, size: 15))
                        .foregroundStyle(Vintage.ivory.opacity(0.7))
                }
                .buttonStyle(.plain)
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
            GuideSection(title: "Recent drives") {
                ForEach(drives.prefix(Self.recentCount)) { recording in
                    PlateLink(
                        title: recording.startedAt.formatted(date: .abbreviated, time: .shortened),
                        detail: Self.length(of: recording),
                        symbol: "play.circle"
                    ) {
                        browsing = .drive(recording)
                    }
                }
                PlateLink(
                    title: "All recordings",
                    detail: drives.count == 1 ? "1 drive" : "\(drives.count) drives",
                    symbol: "list.bullet"
                ) {
                    browsing = .all
                }
            }
        }
    }

    /// `12 min`, or `40 s` for a short one.
    private static func length(of recording: Recording) -> String {
        let length = Duration.seconds(recording.duration.rounded())
        return recording.duration < 60
            ? length.formatted(.units(allowed: [.seconds], width: .abbreviated))
            : length.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    private var whatItDoes: some View {
        GuideSection(title: "What it does") {
            GuideRow(
                title: "Live from your ignition",
                text: "Engine speed on a period rev counter, with temperature, battery voltage and ignition advance, straight from your 123\\TUNE+ over Bluetooth."
            ) {
                Image(systemName: "gauge.with.needle")
            }
            GuideRow(
                title: "Speed and drives",
                text: "Your GPS speed on the dashboard. Record a drive with its engine data and play it back from the driver's seat."
            ) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
            }
            GuideRow(
                title: "Only reads",
                text: "TuneDash never changes your ignition's curves or settings."
            ) {
                Image(systemName: "lock.shield")
            }
        }
    }

    private var setUp: some View {
        GuideSection(title: "Setting up") {
            GuideRow(text: "Switch on the ignition. The 123\\TUNE+ can only be found while it has power.") {
                StepNumber(1)
            }
            GuideRow(text: "If the official 123\\TUNE+ app is connected, close it. The ignition usually talks to one app at a time.") {
                StepNumber(2)
            }
            GuideRow(text: "Tap Connect, allow Bluetooth and pick your unit. From then on TuneDash connects to it by itself whenever you open the app.") {
                StepNumber(3)
            }
            Text("No car at hand? Try the demo: a simulated engine drives the gauges, so you can look around first.")
                .font(Vintage.font(.footnote, size: 13))
                .foregroundStyle(Vintage.ivory.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var safetyPlate: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(Vintage.amber)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text("Not while driving")
                    .font(Vintage.font(.headline, size: 16))
                    .foregroundStyle(Vintage.ivory)
                Text("Don't operate TuneDash while driving. Set it up before you set off, with the phone in a holder, and leave the buttons to a passenger or until you've stopped. Keep your eyes on the road.")
                    .font(Vintage.font(.subheadline, size: 14))
                    .foregroundStyle(Vintage.ivory.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .trimPlate(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var statusPlate: some View {
        HStack(spacing: 14) {
            Jewel(color: statusColor, lit: model.status != .disconnected)
                .frame(width: 18, height: 18)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(statusTitle)
                    .font(Vintage.font(.headline, size: 16))
                    .foregroundStyle(Vintage.ivory)
                Text(statusDetail)
                    .font(Vintage.font(.subheadline, size: 14))
                    .foregroundStyle(Vintage.ivory.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if isWaiting {
                ProgressView()
                    .tint(Vintage.ivory)
            }
        }
        .padding(18)
        .trimPlate(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var isWaiting: Bool {
        switch model.status {
        case .connecting, .retrying: true
        case .connected, .disconnected: false
        }
    }

    private var statusColor: Color {
        switch model.status {
        case .disconnected: Vintage.cream(0.4)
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
            return model.isStale ? "Waiting for data" : "Live data arriving"
        }
    }

    // MARK: - Actions

    /// Compact puts the demo and "Not now" side by side, for landscape.
    private func actions(compact: Bool) -> some View {
        VStack(spacing: 12) {
            if model.target == nil {
                Button {
                    connectRequested = true
                    showingConnection = true
                } label: {
                    Label("Connect your 123\\TUNE+", systemImage: "bolt.horizontal.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TrimButtonStyle(prominent: true))
                let layout = compact ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(spacing: 14))
                layout {
                    Button {
                        model.startDemo()
                        finish()
                    } label: {
                        Label("Try the demo", systemImage: "play.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TrimButtonStyle())
                    Button("Not now") { finish() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Vintage.ivory.opacity(0.7))
                }
            } else {
                Button {
                    finish()
                } label: {
                    Text("Open the dashboard")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TrimButtonStyle(prominent: model.status == .connected))
                Button("Try the demo") {
                    model.startDemo()
                    finish()
                }
                .buttonStyle(.plain)
                .foregroundStyle(Vintage.ivory.opacity(0.7))
                .padding(.top, 2)
            }
        }
        .font(Vintage.font(.headline, size: 17))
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
        showingConnection || browsing != nil || (welcomeSeen && showingGuide)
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

/// A cream-edged plate with a small heading.
private struct GuideSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .textCase(.uppercase)
                .font(Vintage.font(.caption, size: 12))
                .tracking(1.4)
                .foregroundStyle(Vintage.ivory.opacity(0.55))
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .trimPlate(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct GuideRow<Icon: View>: View {
    var title: LocalizedStringKey?
    let text: LocalizedStringKey
    @ViewBuilder var icon: Icon

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            icon
                .font(.title3)
                .foregroundStyle(Vintage.ivory.opacity(0.85))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                if let title {
                    Text(title)
                        .font(Vintage.font(.headline, size: 16))
                        .foregroundStyle(Vintage.ivory)
                }
                Text(text)
                    .font(Vintage.font(.subheadline, size: 14))
                    .foregroundStyle(Vintage.ivory.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A row on a plate that opens something: icon, title, detail and a chevron.
private struct PlateLink: View {
    let title: String
    let detail: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(Vintage.ivory.opacity(0.85))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Vintage.font(.headline, size: 16))
                        .foregroundStyle(Vintage.ivory)
                    Text(detail)
                        .font(Vintage.font(.subheadline, size: 14))
                        .foregroundStyle(Vintage.ivory.opacity(0.65))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Vintage.ivory.opacity(0.4))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A step's number on a small round plate.
private struct StepNumber: View {
    let number: Int

    init(_ number: Int) {
        self.number = number
    }

    var body: some View {
        Text(verbatim: "\(number)")
            .font(Vintage.font(.subheadline, size: 14))
            .foregroundStyle(Vintage.ivory)
            .frame(width: 26, height: 26)
            .trimPlate(Circle(), lineWidth: 1.5)
            .accessibilityLabel("Step \(number)")
    }
}

#Preview("First launch") {
    LaunchView {}
        .environment(DashboardModel())
        .preferredColorScheme(.dark)
}
