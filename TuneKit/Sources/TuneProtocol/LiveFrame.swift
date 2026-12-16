/// Live-data channels. The channel is the first byte of every 5-byte frame.
public enum LiveChannel: UInt8, CaseIterable, Sendable {
    case rpm = 0x30              // '0'
    case advance = 0x31          // '1'
    case manifoldPressure = 0x32 // '2'
    case temperature = 0x33      // '3'
    case tuningMode = 0x34       // '4'
    case coilCurrent = 0x35      // '5'
    case voltage = 0x41          // 'A'
    /// Meaning unknown. The official app needs it before it logs data.
    case status = 0x42           // 'B'
}

/// One live-data frame: `[channel, hexHi, hexLo, checksum, terminator]`.
///
/// The value is a byte written as two ASCII hex digits, e.g. RPM 1000 is
/// 20 × 50 → `0x14` → `"14"` → `30 31 34 45 20`.
public struct LiveFrame: Hashable, Sendable {
    public static let length = 5

    public var channel: LiveChannel
    public var value: UInt8

    public init(channel: LiveChannel, value: UInt8) {
        self.channel = channel
        self.value = value
    }

    /// Parses exactly five bytes. Returns nil if the checksum or framing is wrong.
    public init?(bytes: some Collection<UInt8>) {
        guard bytes.count == Self.length else { return nil }
        let b = Array(bytes)
        guard let channel = LiveChannel(rawValue: b[0]),
              let hi = Hex.value(of: b[1]),
              let lo = Hex.value(of: b[2]),
              b[3] == Self.checksum(b[0], b[1], b[2]),
              b[4] == 0x20 || b[4] == 0x0D
        else { return nil }
        self.init(channel: channel, value: hi << 4 | lo)
    }

    public var bytes: [UInt8] {
        let hi = Hex.digit(value >> 4)
        let lo = Hex.digit(value & 0x0F)
        let terminator: UInt8 = channel == .status ? 0x0D : 0x20
        return [channel.rawValue, hi, lo, Self.checksum(channel.rawValue, hi, lo), terminator]
    }

    /// `id + 0x10 + (hi - '0') + (lo - '0')`.
    ///
    /// The device subtracts ASCII '0' even from 'A'...'F', so those digits
    /// count as 17...22, not 10...15. Captured frames confirm this.
    public static func checksum(_ id: UInt8, _ hi: UInt8, _ lo: UInt8) -> UInt8 {
        id &+ 0x10 &+ (hi &- 0x30) &+ (lo &- 0x30)
    }

    /// The checksum the official app (8.2.5) checks: `((id + hi + lo) & 0x3F) + '0'`.
    ///
    /// It equals ``checksum(_:_:_:)`` whenever `id + hi + lo` lies between
    /// 0x80 and 0xBF, which covers every value of channels `0` to `3`. They
    /// differ only for values no ignition should send: `4` 0xFF, `5` 0xEF and
    /// up (27.6 A), `A` 0x9F, 0xF9 and values written with two letters (35 V
    /// and up), and 42 `B` values that all contain a letter (the official app
    /// reads `B` as a decimal rev limit, ×100 rpm). See issue #33.
    public static func officialChecksum(_ id: UInt8, _ hi: UInt8, _ lo: UInt8) -> UInt8 {
        UInt8((Int(id) + Int(hi) + Int(lo)) & 0x3F) + 0x30
    }
}

/// Five bytes shaped like a live frame that the decoder couldn't use: a hex
/// digit as the channel, two hex digits, a checksum byte and a space or `\r`,
/// but on an unknown channel or with a checksum that doesn't match.
///
/// The debug log reports these with both checksum formulas, so a log from a
/// real unit shows which one it uses.
public struct RejectedFrame: Hashable, Sendable {
    public let bytes: [UInt8]

    init?(bytes: some Collection<UInt8>) {
        guard bytes.count == LiveFrame.length else { return nil }
        let b = Array(bytes)
        guard [b[0], b[1], b[2]].allSatisfy({ Hex.value(of: $0) != nil }),
              b[4] == 0x20 || b[4] == 0x0D,
              LiveFrame(bytes: b) == nil
        else { return nil }
        self.bytes = b
    }

    /// The channel character, such as `B`.
    public var channel: Character { Character(Unicode.Scalar(bytes[0])) }
    /// False for channels TuneDash doesn't know, such as `C`. For a known
    /// channel the checksum is what failed.
    public var isKnownChannel: Bool { LiveChannel(rawValue: bytes[0]) != nil }
    public var value: UInt8 { (Hex.value(of: bytes[1]) ?? 0) << 4 | (Hex.value(of: bytes[2]) ?? 0) }
    public var checksum: UInt8 { bytes[3] }
    /// What ``LiveFrame/checksum(_:_:_:)`` expects.
    public var expectedChecksum: UInt8 { LiveFrame.checksum(bytes[0], bytes[1], bytes[2]) }
    /// What ``LiveFrame/officialChecksum(_:_:_:)`` expects.
    public var officialChecksum: UInt8 { LiveFrame.officialChecksum(bytes[0], bytes[1], bytes[2]) }
}

enum Hex {
    static func digit(_ nibble: UInt8) -> UInt8 {
        nibble < 10 ? 0x30 + nibble : 0x41 + nibble - 10
    }

    static func value(of ascii: UInt8) -> UInt8? {
        switch ascii {
        case 0x30...0x39: ascii - 0x30
        case 0x41...0x46: ascii - 0x41 + 10
        case 0x61...0x66: ascii - 0x61 + 10
        default: nil
        }
    }

    static func byte(_ hi: UInt8, _ lo: UInt8) -> UInt8? {
        guard let h = value(of: hi), let l = value(of: lo) else { return nil }
        return h << 4 | l
    }

    static func digits(_ byte: UInt8) -> [UInt8] {
        [digit(byte >> 4), digit(byte & 0x0F)]
    }
}
