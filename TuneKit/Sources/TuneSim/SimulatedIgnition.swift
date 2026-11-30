import TuneProtocol

/// Cuts a byte stream into commands.
///
/// Over BLE every write is one command, but TCP is a stream: the app's `\r`
/// and `v@\r` can arrive as one `\rv@\r` chunk. Commands end in `\r`, except
/// the single-byte tuning keys. `$` keep-alives are dropped.
struct CommandSplitter {
    private var pending: [UInt8] = []

    mutating func feed(_ bytes: [UInt8]) -> [[UInt8]] {
        var commands: [[UInt8]] = []
        for byte in bytes where byte != TuneCommand.keepAlive {
            if pending.isEmpty, [TuneCommand.tuningToggle, TuneCommand.tuningAdvanceUp, TuneCommand.tuningAdvanceDown].contains(byte) {
                commands.append([byte])
                continue
            }
            pending.append(byte)
            if byte == 0x0D || pending.count > 64 {
                commands.append(pending)
                pending.removeAll()
            }
        }
        return commands
    }
}

/// Device-side behavior of the 123\TUNE+: produces live frames and answers the
/// commands the upstream simulator implements.
struct SimulatedIgnition {
    static let firmware = "41-10-45"

    var engine: EngineModel
    var map = IgnitionMap()

    init(profile: EngineModel.Profile) {
        engine = EngineModel(profile: profile, rpmLimit: map.rpmLimit)
    }

    var advance: Double {
        map.advance(rpm: engine.rpm, manifoldPressure: engine.manifoldPressure)
    }

    /// One burst of live data, in the order the real unit sends it.
    func liveFrames() -> [LiveFrame] {
        [
            LiveFrame(channel: .rpm, value: TuneScale.encodeRPM(engine.rpm)),
            LiveFrame(channel: .advance, value: TuneScale.encodeAdvance(advance)),
            LiveFrame(channel: .manifoldPressure, value: TuneScale.encodePressure(engine.manifoldPressure)),
            LiveFrame(channel: .temperature, value: TuneScale.encodeTemperature(engine.temperature)),
            LiveFrame(channel: .tuningMode, value: map.tuningMode ? 0x11 : 0x10),
            LiveFrame(channel: .coilCurrent, value: TuneScale.encodeCurrent(engine.coilCurrent)),
            LiveFrame(channel: .voltage, value: TuneScale.encodeVoltage(engine.voltage)),
            LiveFrame(channel: .status, value: 0x45),
        ]
    }

    enum Reply {
        case respond([UInt8], String)
        case acknowledged(String)
        case unsupported(String)
        case ignored
    }

    /// Handles one write to the rx characteristic.
    mutating func handle(_ raw: [UInt8]) -> Reply {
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

    static func describe(_ bytes: [UInt8]) -> String {
        bytes.map { byte in
            switch byte {
            case 0x0D: "\\r"
            case 0x20...0x7E: String(UnicodeScalar(byte))
            default: "<\(String(byte, radix: 16, uppercase: true))>"
            }
        }.joined()
    }
}
