import Foundation

/// Latest decoded value of every live channel.
public struct LiveData: Equatable, Sendable {
    public var rpm: Double?
    /// Degrees BTDC.
    public var advance: Double?
    /// kPa absolute.
    public var manifoldPressure: Double?
    /// °C, measured inside the ignition unit.
    public var temperature: Double?
    public var voltage: Double?
    public var coilCurrent: Double?
    public var tuningMode: Bool?

    public init() {}

    public mutating func apply(_ frame: LiveFrame) {
        switch frame.channel {
        case .rpm: rpm = TuneScale.rpm(frame.value)
        case .advance: advance = TuneScale.advance(frame.value)
        case .manifoldPressure: manifoldPressure = TuneScale.pressure(frame.value)
        case .temperature: temperature = TuneScale.temperature(frame.value)
        case .tuningMode: tuningMode = frame.value & 0x01 == 0x01
        case .coilCurrent: coilCurrent = TuneScale.current(frame.value)
        case .voltage: voltage = TuneScale.voltage(frame.value)
        case .status: break
        }
    }
}

/// Response to `v@\r`: the echo `v@\r`, then text that ends in a space.
/// The text starts with voltage, temperature and pressure (2 hex digits
/// each), followed by the cylinder count, the active curve, a separator and
/// the firmware version, e.g. `434974` + `41-10-45` (4 cylinders, curve 1,
/// version 1.0). Later firmware may add fields; like the official app's
/// parser, this needs at least 11 characters and reads the first 6.
public struct VersionReport: Equatable, Sendable {
    public static let prefix: [UInt8] = Array("v@\r".utf8)
    /// The official app rejects shorter replies.
    static let minimumTextLength = 11
    /// Longer text isn't a version report; the decoder stops looking.
    static let maximumTextLength = 40

    public var voltage: Double
    public var temperature: Double
    public var manifoldPressure: Double
    /// Everything after the readings, such as `41-10-45`.
    public var firmware: String

    public init(voltage: Double, temperature: Double, manifoldPressure: Double, firmware: String) {
        self.voltage = voltage
        self.temperature = temperature
        self.manifoldPressure = manifoldPressure
        self.firmware = firmware
    }

    /// Parses the reply text, without the echo and the closing space.
    public init?(text: some Collection<UInt8>) {
        let b = Array(text)
        guard b.count >= Self.minimumTextLength, b.count <= Self.maximumTextLength,
              b.allSatisfy({ (0x21...0x7E).contains($0) }),
              let volt = Hex.byte(b[0], b[1]),
              let temp = Hex.byte(b[2], b[3]),
              let pressure = Hex.byte(b[4], b[5])
        else { return nil }
        self.init(
            voltage: TuneScale.voltage(volt),
            temperature: TuneScale.temperature(temp),
            manifoldPressure: TuneScale.pressure(pressure),
            firmware: String(decoding: b[6...], as: UTF8.self)
        )
    }

    enum Match {
        /// Not a report: the decoder skips the echo.
        case none
        /// Could still become one once more bytes arrive.
        case incomplete
        /// A report, and how many bytes it took, echo and terminator included.
        case report(VersionReport, length: Int)
    }

    /// Looks for a reply at the start of `bytes`, which start with `prefix`.
    static func match(_ bytes: ArraySlice<UInt8>) -> Match {
        let start = bytes.startIndex
        var i = start + prefix.count
        // The official app trims the text, so skip what it would trim.
        while i < bytes.endIndex, bytes[i] == 0x20 || bytes[i] == 0x0D { i += 1 }
        let textStart = i
        while i < bytes.endIndex, bytes[i] != 0x20, bytes[i] != 0x0D {
            if i - textStart >= maximumTextLength { return .none }
            i += 1
        }
        guard i < bytes.endIndex else { return .incomplete }
        guard let report = VersionReport(text: bytes[textStart..<i]) else { return .none }
        return .report(report, length: i + 1 - start)
    }

    /// Encodes a response (the simulator uses this).
    public static func encode(voltage: Double, temperature: Double, manifoldPressure: Double, firmware: String) -> [UInt8] {
        var out = prefix
        out += Hex.digits(TuneScale.encodeVoltage(voltage))
        out += Hex.digits(TuneScale.encodeTemperature(temperature))
        out += Hex.digits(TuneScale.encodePressure(manifoldPressure))
        let text = Array(firmware.utf8.prefix(8)) + [0x20]
        out += text + Array(repeating: 0x20, count: 9 - text.count)
        return out
    }
}

public enum TuneMessage: Equatable, Sendable {
    case live(LiveFrame)
    case version(VersionReport)
}

/// Turns the serial byte stream (BRSP or Nordic UART) into messages.
///
/// BLE notifications can split a frame or join several, so this keeps the
/// unfinished tail between calls. Bytes it can't match (echoes, unknown
/// responses) are skipped and counted.
public struct TuneStreamDecoder: Sendable {
    public private(set) var skippedBytes = 0
    /// The frame-shaped bytes the last `feed` skipped (counted in
    /// `skippedBytes` too). Replies to other apps' commands can end in one,
    /// such as the `0629\r` closing a curve read.
    public private(set) var rejectedFrames: [RejectedFrame] = []
    private var buffer: [UInt8] = []

    public init() {}

    public mutating func feed(_ bytes: some Sequence<UInt8>) -> [TuneMessage] {
        buffer.append(contentsOf: bytes)
        rejectedFrames.removeAll()
        var messages: [TuneMessage] = []
        var i = 0

        scan: while i < buffer.count {
            let remaining = buffer.count - i

            let prefixLength = min(remaining, VersionReport.prefix.count)
            if buffer[i..<i + prefixLength].elementsEqual(VersionReport.prefix.prefix(prefixLength)) {
                guard remaining > VersionReport.prefix.count else { break scan }
                switch VersionReport.match(buffer[i...]) {
                case .incomplete:
                    break scan
                case .report(let report, let length):
                    messages.append(.version(report))
                    i += length
                    continue
                case .none:
                    break
                }
            }

            // Every channel is a hex digit, known or not.
            if Hex.value(of: buffer[i]) != nil {
                guard remaining >= LiveFrame.length else { break scan }
                let window = buffer[i..<i + LiveFrame.length]
                if let frame = LiveFrame(bytes: window) {
                    messages.append(.live(frame))
                    i += LiveFrame.length
                    continue
                }
                if let rejected = RejectedFrame(bytes: window) {
                    rejectedFrames.append(rejected)
                    skippedBytes += LiveFrame.length
                    i += LiveFrame.length
                    continue
                }
            }

            skippedBytes += 1
            i += 1
        }

        buffer.removeFirst(i)
        return messages
    }

    public mutating func reset() {
        buffer.removeAll()
        rejectedFrames.removeAll()
        skippedBytes = 0
    }
}
