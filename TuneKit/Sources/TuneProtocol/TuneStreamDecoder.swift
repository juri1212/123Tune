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

/// Response to `v@\r`: `v@\r` + voltage, temperature, pressure (2 hex digits each)
/// + version text such as `41-10-45 `.
public struct VersionReport: Equatable, Sendable {
    public static let prefix: [UInt8] = Array("v@\r".utf8)
    public static let length = prefix.count + 6 + 9

    public var voltage: Double
    public var temperature: Double
    public var manifoldPressure: Double
    public var firmware: String

    public init(voltage: Double, temperature: Double, manifoldPressure: Double, firmware: String) {
        self.voltage = voltage
        self.temperature = temperature
        self.manifoldPressure = manifoldPressure
        self.firmware = firmware
    }

    public init?(bytes: some Collection<UInt8>) {
        let b = Array(bytes)
        guard b.count == Self.length, b.starts(with: Self.prefix),
              let volt = Hex.byte(b[3], b[4]),
              let temp = Hex.byte(b[5], b[6]),
              let pressure = Hex.byte(b[7], b[8])
        else { return nil }
        let text = String(decoding: b[9...], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        self.init(
            voltage: TuneScale.voltage(volt),
            temperature: TuneScale.temperature(temp),
            manifoldPressure: TuneScale.pressure(pressure),
            firmware: text
        )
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
    private var buffer: [UInt8] = []

    public init() {}

    public mutating func feed(_ bytes: some Sequence<UInt8>) -> [TuneMessage] {
        buffer.append(contentsOf: bytes)
        var messages: [TuneMessage] = []
        var i = 0

        scan: while i < buffer.count {
            let remaining = buffer.count - i

            let prefixLength = min(remaining, VersionReport.prefix.count)
            if buffer[i..<i + prefixLength].elementsEqual(VersionReport.prefix.prefix(prefixLength)) {
                guard remaining >= VersionReport.length else { break scan }
                if let report = VersionReport(bytes: buffer[i..<i + VersionReport.length]) {
                    messages.append(.version(report))
                    i += VersionReport.length
                    continue
                }
            }

            if LiveChannel(rawValue: buffer[i]) != nil {
                guard remaining >= LiveFrame.length else { break scan }
                if let frame = LiveFrame(bytes: buffer[i..<i + LiveFrame.length]) {
                    messages.append(.live(frame))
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
        skippedBytes = 0
    }
}
