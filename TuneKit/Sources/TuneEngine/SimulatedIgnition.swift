import TuneProtocol

/// Device-side behavior of the 123\TUNE+: produces live frames and answers the
/// commands the upstream simulator implements.
///
/// The Mac simulator streams it over Bluetooth and TCP; the app's demo mode
/// runs it in-process.
public struct SimulatedIgnition: Sendable {
    public static let firmware = "41-10-45"

    public var engine: EngineModel
    public var map = IgnitionMap()

    public init(profile: EngineModel.Profile) {
        engine = EngineModel(profile: profile, rpmLimit: map.rpmLimit)
    }

    /// Whether the ignition key is on. With it off the real unit has no power:
    /// it neither advertises nor sends anything.
    public private(set) var isPoweredOn = true

    /// Turns the key off. The unit forgets tuning mode, as it does without power.
    public mutating func powerOff() {
        guard isPoweredOn else { return }
        isPoweredOn = false
        map.tuningMode = false
        map.tuningOffset = 0
    }

    /// Turns the key on; the engine starts from a standstill.
    public mutating func powerOn() {
        guard !isPoweredOn else { return }
        isPoweredOn = true
        engine.restart()
    }

    /// Advances the engine by `dt` seconds, or lets it cool while the key is off.
    public mutating func step(_ dt: Double) {
        if isPoweredOn {
            engine.step(dt)
        } else {
            engine.park(dt)
        }
    }

    public var advance: Double {
        map.advance(rpm: engine.rpm, manifoldPressure: engine.manifoldPressure)
    }

    /// One burst of live data, in the order the real unit sends it.
    public func liveFrames() -> [LiveFrame] {
        var live = LiveData()
        live.rpm = engine.rpm
        live.advance = advance
        live.manifoldPressure = engine.manifoldPressure
        live.temperature = engine.temperature
        live.tuningMode = map.tuningMode
        live.coilCurrent = engine.coilCurrent
        live.voltage = engine.voltage
        return Self.liveFrames(live)
    }

    /// One burst carrying `live`, as the real unit would send it: for replaying
    /// recorded readings. Missing readings go out as zero.
    public static func liveFrames(_ live: LiveData) -> [LiveFrame] {
        [
            LiveFrame(channel: .rpm, value: TuneScale.encodeRPM(live.rpm ?? 0)),
            LiveFrame(channel: .advance, value: TuneScale.encodeAdvance(live.advance ?? 0)),
            LiveFrame(channel: .manifoldPressure, value: TuneScale.encodePressure(live.manifoldPressure ?? 0)),
            LiveFrame(channel: .temperature, value: TuneScale.encodeTemperature(live.temperature ?? 0)),
            LiveFrame(channel: .tuningMode, value: live.tuningMode == true ? 0x11 : 0x10),
            LiveFrame(channel: .coilCurrent, value: TuneScale.encodeCurrent(live.coilCurrent ?? 0)),
            LiveFrame(channel: .voltage, value: TuneScale.encodeVoltage(live.voltage ?? 0)),
            LiveFrame(channel: .status, value: 0x45),
        ]
    }

    public enum Reply: Sendable {
        case respond([UInt8], String)
        case acknowledged(String)
        case unsupported(String)
        case ignored
    }

    /// Handles one write to the rx characteristic.
    public mutating func handle(_ raw: [UInt8]) -> Reply {
        // The official app pads writes with `$` keep-alives: strip all leading
        // ones and up to two trailing ones, as the original simulator does.
        var bytes = raw.drop { $0 == TuneCommand.keepAlive }
        for _ in 0..<2 where bytes.count > 1 && bytes.last == TuneCommand.keepAlive {
            bytes = bytes.dropLast()
        }
        guard !bytes.isEmpty else { return .ignored }

        switch Array(bytes) {
        case TuneCommand.wake:
            return .respond(TuneCommand.wake, "wake")
        case TuneCommand.versionRequest:
            let response = VersionReport.encode(
                voltage: engine.voltage,
                temperature: engine.temperature,
                manifoldPressure: engine.manifoldPressure,
                firmware: Self.firmware
            )
            return .respond(response, "version request")
        case [TuneCommand.tuningToggle]:
            map.tuningMode.toggle()
            if map.tuningMode { map.tuningOffset = 0 }
            return .acknowledged("tuning mode \(map.tuningMode ? "on" : "off")")
        case [TuneCommand.tuningAdvanceUp]:
            map.tuningOffset += 1
            return .acknowledged("tuning advance \(Int(map.tuningOffset))°")
        case [TuneCommand.tuningAdvanceDown]:
            map.tuningOffset -= 1
            return .acknowledged("tuning advance \(Int(map.tuningOffset))°")
        default:
            return .unsupported(Self.describe(Array(bytes)))
        }
    }

    public static func describe(_ bytes: [UInt8]) -> String {
        bytes.map { byte in
            switch byte {
            case 0x0D: "\\r"
            case 0x20...0x7E: String(UnicodeScalar(byte))
            default: "<\(String(byte, radix: 16, uppercase: true))>"
            }
        }.joined()
    }
}
