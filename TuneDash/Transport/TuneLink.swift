import Foundation

enum LinkEvent {
    /// The byte stream is open; the string names the peer.
    case connected(String)
    case bytes([UInt8])
    /// The link is gone. Nil reason means it was closed on purpose.
    case closed(String?)
}

/// A byte pipe to a 123\TUNE+: Bluetooth (BRSP or Nordic UART), or in Debug builds TCP to the
/// Mac simulator. Both carry the same bytes, so one decoder handles both.
protocol TuneLink: AnyObject {
    var onEvent: ((LinkEvent) -> Void)? { get set }
    func open()
    func send(_ bytes: [UInt8])
    /// Closes without emitting `.closed`.
    func close()
}
