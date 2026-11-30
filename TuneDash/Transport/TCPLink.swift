// Development only. `TCP_LINK` is set in the Debug configuration, so Release
// builds (archives, TestFlight, App Store) contain no TCP code at all.
#if TCP_LINK
import Foundation
import Network

/// Connects to `tune-sim` on a Mac. The iOS Simulator has no Bluetooth, so
/// this is how the app gets data during development.
final class TCPLink: TuneLink {
    var onEvent: ((LinkEvent) -> Void)?

    private let host: String
    private let port: UInt16
    private var connection: NWConnection?

    init(host: String, port: UInt16) {
        self.host = host
        self.port = port
    }

    func open() {
        guard let nwPort = NWEndpoint.Port(rawValue: port), !host.isEmpty else {
            onEvent?(.closed("Invalid host or port"))
            return
        }
        DebugLog.log(.tcp, "Connecting to \(host):\(port)")
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.handle(state) }
        }
        self.connection = connection
        connection.start(queue: .main)
    }

    func send(_ bytes: [UInt8]) {
        connection?.send(content: Data(bytes), completion: .idempotent)
    }

    func close() {
        guard let connection else { return }
        self.connection = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
    }

    private func handle(_ state: NWConnection.State) {
        DebugLog.log(.tcp, "\(host):\(port) \(state)")
        switch state {
        case .ready:
            onEvent?(.connected("\(host):\(port)"))
            receive()
        case .waiting(let error), .failed(let error):
            // .waiting is what a refused connection looks like (tune-sim not running).
            finish(Self.describe(error))
        default:
            break
        }
    }

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, self.connection != nil else { return }
                if let data, !data.isEmpty {
                    self.onEvent?(.bytes([UInt8](data)))
                }
                if let error {
                    self.finish(Self.describe(error))
                } else if isComplete {
                    self.finish("Simulator closed the connection")
                } else {
                    self.receive()
                }
            }
        }
    }

    private func finish(_ reason: String) {
        guard connection != nil else { return }
        DebugLog.log(.tcp, "Closed: \(reason)")
        close()
        onEvent?(.closed(reason))
    }

    private static func describe(_ error: NWError) -> String {
        if case .posix(.ECONNREFUSED) = error {
            return "Nothing is listening. Is tune-sim running?"
        }
        return error.localizedDescription
    }
}
#endif
