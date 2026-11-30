import Foundation
import Observation
import TuneProtocol

enum ConnectionTarget: Codable, Equatable {
    #if TCP_LINK
    /// `tune-sim` on a Mac, over TCP. Debug builds only.
    case simulator(host: String, port: UInt16)
    #endif
    case bluetooth(id: UUID, name: String)

    #if TCP_LINK
    static let defaultSimulator = ConnectionTarget.simulator(host: "localhost", port: 12300)
    #endif

    var title: String {
        switch self {
        #if TCP_LINK
        case .simulator: "Simulator"
        #endif
        case .bluetooth(_, let name): name
        }
    }

    var detail: String {
        switch self {
        #if TCP_LINK
        case .simulator(let host, let port): "\(host):\(port)"
        #endif
        case .bluetooth: "Bluetooth"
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

    let bluetooth = BluetoothCentral()

    @ObservationIgnored private var link: TuneLink?
    @ObservationIgnored private var decoder = TuneStreamDecoder()
    @ObservationIgnored private var lastFrameAt: Date?
    @ObservationIgnored private var framesThisSecond = 0
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?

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
        // A simulator target saved by a Debug build doesn't decode in Release, so it's nil there.
        if let saved = Self.savedTarget {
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
        closeLink()
        self.target = target
        Self.savedTarget = target
        clearReadings()
        status = .connecting
        openLink()
    }

    func disconnect() {
        closeLink()
        target = nil
        Self.savedTarget = nil
        status = .disconnected
        clearReadings()
    }

    func resetPeak() {
        peakRPM = isStale ? 0 : (live.rpm ?? 0)
    }

    private func openLink() {
        guard let target else { return }
        let link: TuneLink = switch target {
        #if TCP_LINK
        case .simulator(let host, let port): TCPLink(host: host, port: port)
        #endif
        case .bluetooth(let id, let name): bluetooth.makeLink(id: id, name: name)
        }
        link.onEvent = { [weak self] event in self?.handle(event) }
        self.link = link
        decoder.reset()
        // While retrying, keep the last error on screen rather than flicker to "connecting".
        if case .retrying = status {} else { status = .connecting }
        link.open()
    }

    private func closeLink() {
        retry?.cancel()
        retry = nil
        link?.onEvent = nil
        link?.close()
        link = nil
    }

    private func handle(_ event: LinkEvent) {
        switch event {
        case .connected:
            status = .connected
            link?.send(TuneCommand.wake)
            link?.send(TuneCommand.versionRequest)
        case .bytes(let bytes):
            for message in decoder.feed(bytes) {
                apply(message)
            }
        case .closed(let reason):
            link = nil
            isStale = true
            status = .retrying(reason ?? "Connection lost")
            scheduleRetry()
        }
    }

    private func apply(_ message: TuneMessage) {
        switch message {
        case .live(let frame):
            live.apply(frame)
            guard frame.channel == .rpm, let rpm = live.rpm else { return }
            lastFrameAt = .now
            framesThisSecond += 1
            if isStale { isStale = false }
            if rpm > peakRPM { peakRPM = rpm }
        case .version(let report):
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
        updateRate = framesThisSecond
        framesThisSecond = 0
        let stale = lastFrameAt.map { Date.now.timeIntervalSince($0) > 2 } ?? true
        if stale != isStale { isStale = stale }
    }

    private func clearReadings() {
        live = LiveData()
        firmware = nil
        peakRPM = 0
        isStale = true
        lastFrameAt = nil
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
