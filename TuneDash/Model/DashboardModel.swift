import CoreLocation
import Foundation
import Observation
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
/// Also feeds GPS fixes and the live readings to the drive recorder.
///
/// The dashboard only reads data. It sends `\r` and the `v@` version request,
/// never tuning or curve commands.
@Observable
final class DashboardModel {
    private(set) var live = LiveData()
    private(set) var status: LinkStatus = .disconnected
    private(set) var target: ConnectionTarget?
    private(set) var firmware: String?
    private(set) var peakRPM = 0.0
    /// True when no RPM frame arrived in the last two seconds.
    private(set) var isStale = true
    /// RPM frames received in the last second.
    private(set) var updateRate = 0
    /// The demo engine's road speed in m/s, nil outside demo mode.
    private(set) var demoSpeed: Double?

    let bluetooth = BluetoothCentral()
    let location = LocationTracker()
    let recorder = DriveRecorder()

    /// While connected or recording, the screen stays on.
    var keepsScreenOn: Bool { status == .connected || recorder.isRecording }

    /// True while the gauges show the simulated engine instead of a car.
    var isDemo: Bool { target == .demo }

    @ObservationIgnored private var link: TuneLink?
    @ObservationIgnored private var decoder = TuneStreamDecoder()
    @ObservationIgnored private var lastFrameAt: Date?
    @ObservationIgnored private var framesThisSecond = 0
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var traffic = TrafficLog()

    private static let savedTargetKey = "connection.target"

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
        location.onLocation = { [weak self] fix in self?.record(fix) }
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
        openLink()
    }

    func disconnect() {
        DebugLog.log(.link, "Disconnect tapped")
        closeLink()
        target = nil
        Self.savedTarget = nil
        status = .disconnected
        clearReadings()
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
        }
    }

    func resetPeak() {
        peakRPM = isStale ? 0 : (live.rpm ?? 0)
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
        recorder.start(creator: Self.appVersion, source: recordingSource)
    }

    func stopRecording() -> DriveRecorder.Summary? {
        guard recorder.session?.isDemo != true else {
            return recorder.stopDemo(played: demoLink?.stopPlaying() ?? 0)
        }
        location.keepsRunningInBackground(false)
        return recorder.stop()
    }

    /// A demo recording ends with the demo, and saves the sample drive.
    private func stopDemoRecording() {
        guard recorder.session?.isDemo == true else { return }
        _ = stopRecording()
    }

    private var demoLink: DemoLink? { link as? DemoLink }

    private func record(_ fix: CLLocation) {
        guard recorder.isRecording else { return }
        // Stale readings would put an old rpm on a new position, and the demo
        // engine's on a real drive would pass for the car's.
        recorder.add(fix, ignition: isStale || isDemo ? nil : live)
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
        link.onSpeed = { [weak self] speed in self?.demoSpeed = speed }
        return link
    }

    private func closeLink() {
        retry?.cancel()
        retry = nil
        link?.onEvent = nil
        (link as? DemoLink)?.onSpeed = nil
        link?.close()
        link = nil
    }

    private func handle(_ event: LinkEvent) {
        switch event {
        case .connected(let peer):
            DebugLog.log(.link, "Link up (\(peer)) on attempt \(attempt). Sending wake and version request")
            attempt = 0
            status = .connected
            send(TuneCommand.wake)
            send(TuneCommand.versionRequest)
        case .bytes(let bytes):
            let skippedBefore = decoder.skippedBytes
            let messages = decoder.feed(bytes)
            traffic.received(bytes, messages: messages.count, skipped: decoder.skippedBytes - skippedBefore)
            for message in messages {
                apply(message)
            }
        case .closed(let reason):
            traffic.flush()
            DebugLog.log(.link, "Link closed: \(reason ?? "no reason"). Retrying in 2 s")
            link = nil
            isStale = true
            status = .retrying(reason ?? "Connection lost")
            scheduleRetry()
        }
    }

    private func send(_ bytes: [UInt8]) {
        DebugLog.log(.data, "TX \(DebugLog.dump(bytes))")
        link?.send(bytes)
    }

    private func apply(_ message: TuneMessage) {
        switch message {
        case .live(let frame):
            live.apply(frame)
            traffic.decoded(frame, live: live)
            guard frame.channel == .rpm, let rpm = live.rpm else { return }
            lastFrameAt = .now
            framesThisSecond += 1
            if isStale {
                isStale = false
                DebugLog.log(.data, "RPM data arriving")
            }
            if rpm > peakRPM { peakRPM = rpm }
        case .version(let report):
            let readings = String(format: "%.1f V, %.0f °C, %.0f kPa", report.voltage, report.temperature, report.manifoldPressure)
            DebugLog.log(.data, "Version report: firmware \"\(report.firmware)\", \(readings)")
            firmware = report.firmware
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
        let stale = lastFrameAt.map { Date.now.timeIntervalSince($0) > 2 } ?? true
        if stale != isStale {
            isStale = stale
            if stale, status == .connected { DebugLog.log(.data, "No RPM frame for 2 s") }
        }
        if status == .connected { traffic.tick(live: live) }
        // Without a GPS fix, the recorder keeps the readings on their own.
        if recorder.isRecording { recorder.addReadings(isStale || isDemo ? nil : live) }
    }

    private func clearReadings() {
        live = LiveData()
        firmware = nil
        peakRPM = 0
        isStale = true
        lastFrameAt = nil
        demoSpeed = nil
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

    mutating func received(_ chunk: [UInt8], messages: Int, skipped newlySkipped: Int) {
        packets += 1
        totalPackets += 1
        bytes += chunk.count
        skipped += newlySkipped
        if totalPackets <= Self.packetLimit || DebugLog.logsEveryPacket {
            let note = newlySkipped > 0 ? ", \(newlySkipped) B not understood" : ""
            DebugLog.log(.data, "RX \(DebugLog.dump(chunk)) → \(messages) msg\(note)")
            if totalPackets == Self.packetLimit, !DebugLog.logsEveryPacket {
                DebugLog.log(.data, "Logged \(Self.packetLimit) packets; from now on a summary every \(Self.summaryInterval) s")
            }
        }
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
        }
        guard seconds > 0 || packets > 0 else { return }
        guard packets > 0 else {
            DebugLog.log(.data, "Last \(seconds) s: nothing received")
            return
        }
        let counts = LiveChannel.allCases
            .compactMap { channel in frames[channel].map { "\(channel) \($0)" } }
            .joined(separator: ", ")
        var line = "Last \(seconds) s: \(packets) packets, \(bytes) B, frames: \(counts.isEmpty ? "none" : counts)"
        if skipped > 0 { line += ", \(skipped) B not understood" }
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
