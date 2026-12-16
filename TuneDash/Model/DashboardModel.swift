import CoreLocation
import Foundation
import Observation
import TuneDashCore
import TuneProtocol
import UIKit

enum ConnectionTarget: Codable, Equatable {
    #if TCP_LINK
    /// `tune-sim` on a Mac, over TCP. Debug builds only.
    case simulator(host: String, port: UInt16)
    #endif
    case bluetooth(id: UUID, name: String)
    /// The simulated engine of demo mode. Never saved, so the next launch
    /// goes back to the saved unit.
    case demo

    #if TCP_LINK
    static let defaultSimulator = ConnectionTarget.simulator(host: "localhost", port: 12300)
    #endif

    var title: String {
        switch self {
        #if TCP_LINK
        case .simulator: "Simulator"
        #endif
        case .bluetooth(_, let name): name
        case .demo: "Demo"
        }
    }

    var detail: String {
        switch self {
        #if TCP_LINK
        case .simulator(let host, let port): "\(host):\(port)"
        #endif
        case .bluetooth: "Bluetooth"
        case .demo: "Simulated engine"
        }
    }

    var logDescription: String {
        switch self {
        #if TCP_LINK
        case .simulator(let host, let port): "tune-sim at \(host):\(port)"
        #endif
        case .bluetooth(let id, let name): "\(name) over Bluetooth (\(id))"
        case .demo: "the demo engine"
        }
    }
}

enum LinkStatus: Equatable {
    case disconnected
    case connecting
    case connected
    /// The link dropped or couldn't open; another attempt follows shortly.
    case retrying(String)
}

/// Owns the active link, decodes the stream and holds what the dashboard shows.
/// Also feeds GPS fixes and the live readings to the drive recorder, and GPS
/// fixes to navigation.
///
/// The dashboard only reads data. Like the official app it sends `$`
/// keep-alives, `\r` and the `v@` version request, never tuning or curve
/// commands.
///
/// The ignition seems to stream live frames only while the engine turns.
/// When the stream stays quiet, the official app asks for `v@`, whose reply
/// carries battery voltage and temperature; this does the same, every few
/// seconds.
@Observable
final class DashboardModel {
    private(set) var live = LiveData()
    private(set) var status: LinkStatus = .disconnected
    private(set) var target: ConnectionTarget?
    private(set) var firmware: String?
    /// The rev counter's peak for the current drive. See `PeakHold`.
    private(set) var peak = PeakHold()
    /// True when no live frame arrived in the last two seconds.
    private(set) var isStale = true
    /// True while the ignition answers `v@` but streams nothing, as it does
    /// with the engine stopped. Battery and temperature are then current.
    private(set) var isEngineOff = false
    /// RPM frames received in the last second.
    private(set) var updateRate = 0
    /// The demo engine's road speed in m/s, nil outside demo mode.
    private(set) var demoSpeed: Double?
    /// The car's g-forces for the G-force gauge, nil without a reading. In demo mode,
    /// the simulated car's (see `DemoGForce`).
    private(set) var gForce: GReading?
    /// The strongest g-forces each way since the gauge's last reset.
    private(set) var gForcePeaks = GForcePeaks()
    /// True while the G-force gauge is on screen: the motion sensors run for it then.
    var showsGForce = false {
        didSet { if showsGForce != oldValue { updateMotion() } }
    }

    let bluetooth = BluetoothCentral()
    let location: LocationTracker
    let motion = MotionTracker()
    let recorder = DriveRecorder()
    /// The route to the next turn, which follows the same GPS fixes.
    let navigation: NavigationModel

    var peakRPM: Double { peak.rpm }
    /// True while a peak is shown but no live rpm arrives: engine or ignition
    /// off, or the link is down. The dashboard fades the peak then, so it
    /// can't pass for a reading; after `PeakHold.defaultExpiry` it's cleared.
    var isPeakHeld: Bool { peak.hasPeak && (isStale || status != .connected) }

    /// While connected, recording or on the way somewhere, the screen stays on.
    var keepsScreenOn: Bool { status == .connected || recorder.isRecording || navigation.isUnderway }

    /// True while the gauges show the simulated engine instead of a car.
    var isDemo: Bool { target == .demo }

    /// What the G-force gauge can show.
    var gForceStatus: MotionTracker.Status {
        guard showsGForce else { return .off }
        return isDemo ? (gForce != nil ? .live : .learning) : motion.status
    }

    /// The unit that's saved to reconnect to, such as the car the demo
    /// disconnected. Nil if none was chosen.
    var savedTarget: ConnectionTarget? { Self.savedTarget }

    @ObservationIgnored private var link: TuneLink?
    @ObservationIgnored private var decoder = TuneStreamDecoder()
    @ObservationIgnored private var lastFrameAt: Date?
    @ObservationIgnored private var framesThisSecond = 0
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var keepAlive: Task<Void, Never>?
    @ObservationIgnored private var connectedAt: Date?
    /// Set while asking a quiet ignition for `v@`, from the first request.
    @ObservationIgnored private var pollingSince: Date?
    @ObservationIgnored private var lastVersionRequestAt: Date?
    @ObservationIgnored private var lastReportAt: Date?
    @ObservationIgnored private var lastPingAt: Date?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var traffic = TrafficLog()
    @ObservationIgnored private var demoGForce = DemoGForce()

    private static let savedTargetKey = "connection.target"
    /// No live frame for this long and the ignition counts as idle (engine
    /// off), as in the official app.
    private static let idleAfter: TimeInterval = 2
    /// How often to ask an idle ignition for battery and temperature. The
    /// official app's replies came every 2 s in a log from a real unit.
    private static let idlePollInterval: TimeInterval = 2
    /// How long a `v@` reply keeps battery and temperature on the gauges.
    private static let reportLifetime: TimeInterval = 12

    init() {
        let location = LocationTracker()
        self.location = location
        navigation = NavigationModel(location: location)
    }

    /// Starts the heartbeat and reconnects to the last device. Debug builds in
    /// the iOS Simulator go straight to tune-sim on localhost.
    func start() {
        guard heartbeat == nil else { return }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        }
        location.onLocation = { [weak self] fix in
            self?.record(fix)
            self?.navigation.locationUpdated(fix)
        }
        location.onAccessChange = { [weak self] access in self?.navigation.accessChanged(to: access) }
        motion.onLive = { [weak self] reading in self?.showGForce(reading) }
        location.resume()
        // A simulator target saved by a Debug build doesn't decode in Release, so it's nil there.
        let saved = Self.savedTarget
        DebugLog.log(.link, "Starting. Saved device: \(saved?.logDescription ?? "none")")
        if let saved {
            connect(to: saved)
            return
        }
        #if TCP_LINK
        if !BluetoothCentral.isSupported {
            connect(to: .defaultSimulator)
        }
        #endif
    }

    func connect(to target: ConnectionTarget) {
        DebugLog.log(.link, "Connect to \(target.logDescription)")
        if target != .demo { stopDemoRecording() }
        attempt = 0
        closeLink()
        self.target = target
        if target != .demo { Self.savedTarget = target }
        clearReadings()
        status = .connecting
        updateMotion()
        openLink()
    }

    func disconnect() {
        DebugLog.log(.link, "Disconnect tapped")
        closeLink()
        target = nil
        Self.savedTarget = nil
        status = .disconnected
        clearReadings()
        updateMotion()
    }

    /// Shows the simulated engine. The saved unit stays saved.
    func startDemo() {
        connect(to: .demo)
    }

    /// Stops the simulated engine and goes back to the saved unit, if there is one.
    func endDemo() {
        guard isDemo else { return }
        DebugLog.log(.link, "Demo ended")
        stopDemoRecording()
        closeLink()
        target = nil
        status = .disconnected
        clearReadings()
        if let saved = Self.savedTarget {
            connect(to: saved)
        } else {
            updateMotion()
        }
    }

    func resetGForcePeaks() {
        gForcePeaks.reset()
    }

    /// The sensors run for the gauge only with the iPhone in the car, not in demo mode.
    private func updateMotion() {
        motion.setDisplay(showsGForce && !isDemo)
        if !showsGForce || isDemo { gForce = nil }
    }

    private func showGForce(_ reading: GReading?) {
        guard showsGForce, !isDemo else { return }
        gForce = reading
        if let reading { gForcePeaks.record(reading) }
    }

    private func showDemoGForce(speed: Double) {
        let reading = demoGForce.update(speed: speed, at: ProcessInfo.processInfo.systemUptime)
        guard showsGForce, isDemo else { return }
        gForce = reading
        gForcePeaks.record(reading)
    }

    func resetPeak() {
        peak.reset(toLive: isStale ? nil : live.rpm, at: .now)
    }

    /// Clears the peak once no live rpm has come for a while, so an old one
    /// isn't there the next time the app opens. Runs every second, and when
    /// the app comes back to the foreground, before the first tick.
    func expirePeak(at now: Date = .now) {
        guard peak.expire(at: now) else { return }
        DebugLog.log(.data, "Peak cleared: no live rpm for \(Int(peak.expiry)) s")
    }

    /// Starts a GPX recording, asking for location access first if needed.
    /// The recording keeps its GPS fixes while the user is in another app.
    /// In demo mode the gauges play the sample drive, and stopping saves the
    /// part that was played.
    func startRecording() {
        guard !isDemo else {
            recorder.startDemo(creator: Self.appVersion)
            if let drive = DemoDrive.timeline { demoLink?.play(drive) }
            return
        }
        location.requestAccess()
        location.keepsRunningInBackground(true)
        motion.start()
        recorder.start(creator: Self.appVersion, source: recordingSource)
    }

    func stopRecording() -> DriveRecorder.Summary? {
        guard recorder.session?.isDemo != true else {
            return recorder.stopDemo(played: demoLink?.stopPlaying() ?? 0)
        }
        location.keepsRunningInBackground(false)
        motion.stop()
        return recorder.stop()
    }

    /// A demo recording ends with the demo, and saves the sample drive.
    private func stopDemoRecording() {
        guard recorder.session?.isDemo == true else { return }
        _ = stopRecording()
    }

    private var demoLink: DemoLink? { link as? DemoLink }

    private func record(_ fix: CLLocation) {
        // Every fix goes to the motion sensors, which learn from it for the gauge too.
        let gForce = motion.reading(at: fix)
        guard recorder.isRecording else { return }
        // Stale readings would put an old rpm on a new position, and the demo
        // engine's on a real drive would pass for the car's.
        recorder.add(fix, ignition: isStale || isDemo ? nil : live, gForce: gForce)
    }

    /// For the track's `src`: `iPhone GPS, 123\TUNE+ firmware 41-10-45`.
    private var recordingSource: String {
        var parts = ["\(UIDevice.current.model) GPS"]
        if let firmware {
            parts.append("\(TuneBLE.advertisedName) firmware \(firmware)")
        } else if target != nil {
            parts.append(TuneBLE.advertisedName)
        }
        return parts.joined(separator: ", ")
    }

    /// `TuneDash 0.1 (12)`
    private static var appVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "TuneDash \(version) (\(build))"
    }

    private func openLink() {
        guard let target else { return }
        let link: TuneLink = switch target {
        #if TCP_LINK
        case .simulator(let host, let port): TCPLink(host: host, port: port)
        #endif
        case .bluetooth(let id, let name): bluetooth.makeLink(id: id, name: name)
        case .demo: makeDemoLink()
        }
        link.onEvent = { [weak self] event in self?.handle(event) }
        self.link = link
        decoder.reset()
        traffic = TrafficLog()
        attempt += 1
        DebugLog.log(.link, "Opening link, attempt \(attempt)")
        // While retrying, keep the last error on screen rather than flicker to "connecting".
        if case .retrying = status {} else { status = .connecting }
        link.open()
    }

    private func makeDemoLink() -> DemoLink {
        let link = DemoLink()
        link.onSpeed = { [weak self] speed in
            self?.demoSpeed = speed
            self?.showDemoGForce(speed: speed)
        }
        return link
    }

    private func closeLink() {
        retry?.cancel()
        retry = nil
        stopKeepAlive()
        link?.onEvent = nil
        (link as? DemoLink)?.onSpeed = nil
        link?.close()
        link = nil
    }

    private func handle(_ event: LinkEvent) {
        switch event {
        case .connected(let peer):
            DebugLog.log(.link, "Link up (\(peer)) on attempt \(attempt). Sending keep-alive and wake, as the official app does")
            attempt = 0
            status = .connected
            connectedAt = .now
            ping()
            send(TuneCommand.wake)
            startKeepAlive()
        case .bytes(let bytes):
            let skippedBefore = decoder.skippedBytes
            let messages = decoder.feed(bytes)
            traffic.received(bytes, messages: messages.count, skipped: decoder.skippedBytes - skippedBefore, rejected: decoder.rejectedFrames)
            for message in messages {
                apply(message)
            }
            // The official app answers every `\r` of the running stream with a
            // keep-alive. At most one per 0.1 s here, so writes can't pile up.
            if !isStale, bytes.contains(0x0D), lastPingAt.map({ Date.now.timeIntervalSince($0) >= 0.1 }) ?? true {
                ping()
            }
        case .closed(let reason):
            stopKeepAlive()
            traffic.flush()
            DebugLog.log(.link, "Link closed: \(reason ?? "no reason"). Retrying in 2 s")
            link = nil
            isStale = true
            resetIdleState()
            status = .retrying(reason ?? "Connection lost")
            scheduleRetry()
        }
    }

    private func send(_ bytes: [UInt8], quietly: Bool = false) {
        if !quietly { DebugLog.log(.data, "TX \(DebugLog.dump(bytes))") }
        link?.send(bytes)
    }

    /// Sends a `$` keep-alive. Only the first of a link goes into the log;
    /// the traffic summaries count the rest.
    private func ping() {
        guard status == .connected, link != nil else { return }
        lastPingAt = .now
        send([TuneCommand.keepAlive], quietly: !traffic.sentKeepAlive())
    }

    /// Pings every 1.65 s while the link is up, like the official app.
    private func startKeepAlive() {
        keepAlive?.cancel()
        keepAlive = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(TuneCommand.keepAliveInterval))
                guard !Task.isCancelled else { return }
                self?.ping()
            }
        }
    }

    private func stopKeepAlive() {
        keepAlive?.cancel()
        keepAlive = nil
    }

    /// Asks a quiet ignition for `v@` every few seconds. The reply carries
    /// battery voltage and temperature, which the stream only sends while the
    /// engine turns. The first request of a quiet spell is logged.
    private func pollIfIdle(at now: Date) {
        guard isStale, let connectedAt, now.timeIntervalSince(connectedAt) >= Self.idleAfter else { return }
        if let last = lastVersionRequestAt, now.timeIntervalSince(last) < Self.idlePollInterval { return }
        let first = pollingSince == nil
        if first {
            pollingSince = now
            DebugLog.log(.data, "No live data: the engine is probably off. Asking for battery and temperature (v@) every \(Int(Self.idlePollInterval)) s")
        }
        lastVersionRequestAt = now
        traffic.sentRequest()
        send(TuneCommand.withKeepAlive(TuneCommand.versionRequest), quietly: !first)
    }

    private func apply(_ message: TuneMessage) {
        switch message {
        case .live(let frame):
            live.apply(frame)
            traffic.decoded(frame, live: live)
            lastFrameAt = .now
            if isStale {
                isStale = false
                isEngineOff = false
                pollingSince = nil
                DebugLog.log(.data, "Live data arriving")
            }
            guard frame.channel == .rpm, let rpm = live.rpm else { return }
            framesThisSecond += 1
            peak.record(rpm, at: .now)
        case .version(let report):
            // Logged once per quiet spell; the gauges show the rest.
            if !isEngineOff || report.firmware != firmware {
                let readings = String(format: "%.1f V, %.0f °C, %.0f kPa", report.voltage, report.temperature, report.manifoldPressure)
                DebugLog.log(.data, "Version report: firmware \"\(report.firmware)\", \(readings)")
            }
            firmware = report.firmware
            live.voltage = report.voltage
            live.temperature = report.temperature
            live.manifoldPressure = report.manifoldPressure
            lastReportAt = .now
            if isStale { isEngineOff = true }
        }
    }

    private func scheduleRetry() {
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.link == nil, self.target != nil else { return }
            self.openLink()
        }
    }

    private func tick() {
        location.expireStale()
        updateRate = framesThisSecond
        framesThisSecond = 0
        let now = Date.now
        expirePeak(at: now)
        let stale = lastFrameAt.map { now.timeIntervalSince($0) > Self.idleAfter } ?? true
        if stale != isStale {
            isStale = stale
            if stale, status == .connected { DebugLog.log(.data, "No live frame for \(Int(Self.idleAfter)) s") }
        }
        // Without a GPS fix, the recorder keeps the readings on their own.
        if recorder.isRecording { recorder.addReadings(isStale || isDemo ? nil : live) }
        guard status == .connected else { return }
        pollIfIdle(at: now)
        isEngineOff = isStale && lastReportAt.map { now.timeIntervalSince($0) < Self.reportLifetime } == true
        traffic.tick(live: live)
    }

    private func clearReadings() {
        live = LiveData()
        firmware = nil
        peak.reset()
        isStale = true
        lastFrameAt = nil
        resetIdleState()
        demoSpeed = nil
        demoGForce = DemoGForce()
        // Peaks from the demo or another car aren't this one's.
        gForce = nil
        gForcePeaks.reset()
    }

    /// Forgets the link's timing, so a new link starts over: keep-alives,
    /// idle detection and how recent the last `v@` reply is.
    private func resetIdleState() {
        isEngineOff = false
        connectedAt = nil
        pollingSince = nil
        lastVersionRequestAt = nil
        lastReportAt = nil
        lastPingAt = nil
    }

    private static var savedTarget: ConnectionTarget? {
        get {
            UserDefaults.standard.data(forKey: savedTargetKey)
                .flatMap { try? JSONDecoder().decode(ConnectionTarget.self, from: $0) }
        }
        set {
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: savedTargetKey)
        }
    }
}

/// Writes the received stream to the debug log: every packet for the first
/// `packetLimit` packets of a link (or always, if the user turned that on),
/// then a summary every `summaryInterval` seconds.
private struct TrafficLog {
    static let packetLimit = 200
    static let summaryInterval = 10

    private var packets = 0
    private var bytes = 0
    private var skipped = 0
    private var frames: [LiveChannel: Int] = [:]
    private var seconds = 0
    private var totalPackets = 0
    private var seenChannels: Set<LiveChannel> = []
    private var keepAlives = 0
    private var totalKeepAlives = 0
    private var requests = 0
    /// Replies to the official app's commands can carry the ignition's PIN.
    private var foreignReplies = ForeignReplyFilter()
    /// Frame-shaped bytes the decoder rejected: each distinct one is logged,
    /// up to `rejectLimit` per link, and the summaries count them all.
    static let rejectLimit = 20
    private var loggedRejects: Set<RejectedFrame> = []
    private var checksumFailures = 0
    private var officialChecksumPasses = 0
    private var unknownChannels: [Character: Int] = [:]

    /// Counts a `$` keep-alive. True for the first of the link, which gets logged.
    mutating func sentKeepAlive() -> Bool {
        keepAlives += 1
        totalKeepAlives += 1
        return totalKeepAlives == 1
    }

    /// Counts a `v@` request.
    mutating func sentRequest() {
        requests += 1
    }

    mutating func received(_ chunk: [UInt8], messages: Int, skipped newlySkipped: Int, rejected: [RejectedFrame]) {
        packets += 1
        totalPackets += 1
        bytes += chunk.count
        skipped += newlySkipped
        let foreign = foreignReplies.command(in: chunk)
        // Other apps' replies end in frame-shaped checksums (`0629\r`); they
        // aren't live data, and the PIN read is among them.
        if foreign == nil { note(rejected) }
        if totalPackets <= Self.packetLimit || DebugLog.logsEveryPacket {
            if let foreign {
                DebugLog.log(.data, "RX \(chunk.count) B: reply to another app's \(foreign) command, not logged (it can contain the PIN)")
            } else {
                let note = newlySkipped > 0 ? ", \(newlySkipped) B not understood" : ""
                DebugLog.log(.data, "RX \(DebugLog.dump(chunk)) → \(messages) msg\(note)")
            }
            if totalPackets == Self.packetLimit, !DebugLog.logsEveryPacket {
                DebugLog.log(.data, "Logged \(Self.packetLimit) packets; from now on a summary every \(Self.summaryInterval) s")
            }
        }
    }

    private mutating func note(_ rejected: [RejectedFrame]) {
        for frame in rejected {
            if frame.isKnownChannel {
                checksumFailures += 1
                if frame.checksum == frame.officialChecksum { officialChecksumPasses += 1 }
            } else {
                unknownChannels[frame.channel, default: 0] += 1
            }
            guard loggedRejects.count < Self.rejectLimit, loggedRejects.insert(frame).inserted else { continue }
            DebugLog.log(.data, Self.describe(frame))
        }
    }

    /// A rejected frame with what both checksum formulas give, such as
    /// `Frame failed the checksum: 5 B  42 38 46 30 0D  |B8F0.|, channel 'B'
    /// raw 0x8F, checksum '0' 0x30. TuneDash's formula gives 'p' 0x70, the
    /// official app's '0' 0x30 (match)`.
    private static func describe(_ frame: RejectedFrame) -> String {
        func show(_ byte: UInt8) -> String {
            let char = (0x21...0x7E).contains(byte) ? "'\(Character(Unicode.Scalar(byte)))' " : ""
            return "\(char)0x\(DebugLog.hex([byte]))"
        }
        func result(_ checksum: UInt8) -> String {
            show(checksum) + (checksum == frame.checksum ? " (match)" : "")
        }
        let head = frame.isKnownChannel ? "Frame failed the checksum" : "Frame on unknown channel '\(frame.channel)'"
        return "\(head): \(DebugLog.dump(frame.bytes)), channel '\(frame.channel)' raw 0x\(DebugLog.hex([frame.value])), "
            + "checksum \(show(frame.checksum)). TuneDash's formula gives \(result(frame.expectedChecksum)), "
            + "the official app's \(result(frame.officialChecksum))"
    }

    mutating func decoded(_ frame: LiveFrame, live: LiveData) {
        frames[frame.channel, default: 0] += 1
        if seenChannels.insert(frame.channel).inserted {
            let id = String(decoding: [frame.channel.rawValue], as: UTF8.self)
            let raw = DebugLog.hex([frame.value])
            DebugLog.log(.data, "First \(frame.channel) frame (channel '\(id)'): raw 0x\(raw) → \(Self.reading(frame.channel, in: live, raw: frame.value))")
        }
    }

    mutating func tick(live: LiveData) {
        seconds += 1
        guard seconds >= Self.summaryInterval else { return }
        flush(live: live)
    }

    /// Logs what arrived since the last summary and starts a new one.
    mutating func flush(live: LiveData? = nil) {
        defer {
            packets = 0
            bytes = 0
            skipped = 0
            frames = [:]
            seconds = 0
            keepAlives = 0
            requests = 0
            checksumFailures = 0
            officialChecksumPasses = 0
            unknownChannels = [:]
        }
        guard seconds > 0 || packets > 0 else { return }
        var sent: [String] = []
        if keepAlives > 0 { sent.append("\(keepAlives) keep-alive\(keepAlives == 1 ? "" : "s")") }
        if requests > 0 { sent.append("\(requests) v@ request\(requests == 1 ? "" : "s")") }
        let sentNote = sent.isEmpty ? "" : " (sent \(sent.joined(separator: ", ")))"
        guard packets > 0 else {
            DebugLog.log(.data, "Last \(seconds) s: nothing received\(sentNote)")
            return
        }
        let counts = LiveChannel.allCases
            .compactMap { channel in frames[channel].map { "\(channel) \($0)" } }
            .joined(separator: ", ")
        var line = "Last \(seconds) s: \(packets) packets, \(bytes) B, frames: \(counts.isEmpty ? "none" : counts)"
        if skipped > 0 { line += ", \(skipped) B not understood" }
        if checksumFailures > 0 {
            line += ", \(checksumFailures) frame\(checksumFailures == 1 ? "" : "s") failed the checksum (\(officialChecksumPasses) pass the official app's)"
        }
        if !unknownChannels.isEmpty {
            let counts = unknownChannels.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
            line += ", unknown channels: " + counts.joined(separator: ", ")
        }
        line += sentNote
        if let live {
            let values = LiveChannel.allCases
                .filter { $0 != .status && frames[$0] != nil }
                .map { Self.reading($0, in: live, raw: nil) }
            if !values.isEmpty { line += ". Now: " + values.joined(separator: ", ") }
        }
        DebugLog.log(.data, line)
    }

    /// The channel's current value with a short label, such as `advance 12.4°`.
    private static func reading(_ channel: LiveChannel, in live: LiveData, raw: UInt8?) -> String {
        func format(_ value: Double?, _ pattern: String) -> String {
            value.map { String(format: pattern, $0) } ?? "?"
        }
        return switch channel {
        case .rpm: format(live.rpm, "%.0f rpm")
        case .advance: "advance " + format(live.advance, "%.1f°")
        case .manifoldPressure: "MAP " + format(live.manifoldPressure, "%.0f kPa")
        case .temperature: "temp " + format(live.temperature, "%.0f °C")
        case .tuningMode: "tuning " + (live.tuningMode.map { $0 ? "on" : "off" } ?? "?")
        case .coilCurrent: "coil " + format(live.coilCurrent, "%.1f A")
        case .voltage: "battery " + format(live.voltage, "%.1f V")
        case .status: "status " + (raw.map { "0x" + DebugLog.hex([$0]) } ?? "?")
        }
    }
}
