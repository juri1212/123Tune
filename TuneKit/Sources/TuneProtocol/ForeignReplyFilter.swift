/// Spots replies to commands another app sent, so the debug log can leave
/// them out.
///
/// iOS shares one connection to the ignition between all apps on the phone,
/// so while the official app is open its replies reach TuneDash too. The
/// ignition echoes each command before it answers, and some of these carry
/// the ignition's PIN: `11@` reads it, `PW…!` sends it, and `VV-AAA` writes
/// an EEPROM cell. People share the debug log, so none of it goes in.
public struct ForeignReplyFilter: Sendable {
    /// Read commands whose replies may be logged: TuneDash sends `v@` itself.
    private static let loggable: Set<String> = ["v@"]

    /// The command whose reply is still arriving, while one is.
    private var hiding: String?

    public init() {}

    /// The other app's command that `chunk` answers, such as `11@`, if the
    /// chunk must stay out of the log. A reply can span several chunks;
    /// everything up to its closing `\r` counts as part of it.
    public mutating func command(in chunk: [UInt8]) -> String? {
        if let name = hiding {
            if chunk.contains(0x0D) { hiding = nil }
            return name
        }
        guard let (name, end) = Self.foreignEcho(in: chunk) else { return nil }
        if !chunk[end...].contains(0x0D) { hiding = name }
        return name
    }

    /// The first echo of a command other than `v@`, and where it ends.
    static func foreignEcho(in b: [UInt8]) -> (String, Int)? {
        for i in b.indices {
            // `11@\r`, `I@\r`: a read, named by one or two characters. A live
            // frame can look similar (rpm 0 is `000@`), but its name is longer.
            if b[i] == 0x40, i + 1 < b.count, b[i + 1] == 0x0D {
                var start = i
                while start > 0, i - start < 3, isAlphanumeric(b[start - 1]) { start -= 1 }
                let name = String(decoding: b[start...i], as: UTF8.self)
                if (2...3).contains(name.count), !loggable.contains(name) { return (name, i + 2) }
            }
            // `PW…!`: authorization with the PIN.
            if b[i] == 0x50, i + 1 < b.count, b[i + 1] == 0x57 {
                return ("PW", i + 2)
            }
            // `VV-AAA\r`: an EEPROM write, value then address.
            if b[i] == 0x2D, i >= 2, i + 4 < b.count,
               [b[i - 2], b[i - 1], b[i + 1], b[i + 2], b[i + 3]].allSatisfy({ Hex.value(of: $0) != nil }),
               b[i + 4] == 0x0D {
                return ("write", i + 5)
            }
        }
        return nil
    }

    private static func isAlphanumeric(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
    }
}
