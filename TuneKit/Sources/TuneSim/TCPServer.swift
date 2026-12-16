import Foundation
import Network

/// Serves the same serial byte stream over TCP.
///
/// The iOS Simulator has no Bluetooth, so the app connects here instead
/// (localhost from the Simulator, or the Mac's IP from an iPhone on the same Wi-Fi).
final class TCPServer {
    var onReceive: (([UInt8], _ reply: @escaping ([UInt8]) -> Void) -> Void)?
    var onLog: ((String) -> Void)?

    var clientCount: Int { clients.count }
    var isStreaming: Bool { !clients.isEmpty }

    private var listener: NWListener?
    private var clients: [ObjectIdentifier: NWConnection] = [:]
    private var splitters: [ObjectIdentifier: CommandSplitter] = [:]

    func start(port: UInt16) throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NWError.posix(.EINVAL)
        }
        // Reuse the port right away when the ignition comes back on.
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: nwPort)
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready: self?.onLog?("TCP: listening on port \(port)")
                case .failed(let error): self?.onLog?("TCP: listener failed: \(error.localizedDescription)")
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    /// Drops every client and stops listening, so connections are refused, as
    /// with a unit that has no power. `start(port:)` listens again.
    func stop() {
        listener?.cancel()
        listener = nil
        for connection in clients.values {
            connection.cancel()
        }
        clients.removeAll()
        splitters.removeAll()
    }

    func send(_ bytes: [UInt8]) {
        let data = Data(bytes)
        for connection in clients.values {
            connection.send(content: data, completion: .idempotent)
        }
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        let peer = "\(connection.endpoint)"
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch state {
                case .ready:
                    self.clients[id] = connection
                    self.onLog?("TCP: \(peer) connected (\(self.clients.count) total)")
                    self.receive(on: connection)
                case .failed, .cancelled:
                    self.splitters[id] = nil
                    if self.clients.removeValue(forKey: id) != nil {
                        self.onLog?("TCP: \(peer) disconnected (\(self.clients.count) total)")
                    }
                default:
                    break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let data, !data.isEmpty {
                    let id = ObjectIdentifier(connection)
                    for command in self.splitters[id, default: CommandSplitter()].feed([UInt8](data)) {
                        self.onReceive?(command) { reply in
                            connection.send(content: Data(reply), completion: .idempotent)
                        }
                    }
                }
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    self.receive(on: connection)
                }
            }
        }
    }
}
