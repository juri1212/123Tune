/// GATT layout of the 123\TUNE+ ignition.
///
/// A unit carries one of two Bluetooth modules, and each one has its own
/// serial port: a byte stream is written to `rx` and comes back as
/// notifications on `tx`. The bytes on top are the same for both. The
/// official 123\Tune+ app (8.2.5 for Android) supports both modules.
public enum TuneBLE {
    /// Local name the ignition advertises (one literal backslash).
    public static let advertisedName = "123\\TUNE+"

    public static let batteryServiceUUID = "180F"
    public static let batteryLevelCharacteristicUUID = "2A19"

    /// Written to the BRSP mode characteristic to start serial data mode.
    public static let dataMode: UInt8 = 0x01

    /// Value of the BRSP info characteristic as captured from a real unit.
    public static let infoValue: [UInt8] = [
        0x03, 0x00, 0x02, 0x18, 0x00, 0x1A, 0x00, 0x1C, 0x00,
        0x1D, 0x00, 0x1F, 0x00, 0x21, 0x00, 0x22, 0x00,
    ]
}

/// A serial port over GATT: the client writes requests to `rx` and
/// subscribes to `tx`, where live data and responses arrive.
public struct SerialProfile: Equatable, Sendable {
    /// Short name for logs.
    public let name: String
    public let serviceUUID: String
    /// Client → ignition (write).
    public let rxCharacteristicUUID: String
    /// Ignition → client (notify).
    public let txCharacteristicUUID: String
    /// Takes `TuneBLE.dataMode` before the stream starts. BRSP only.
    public let modeCharacteristicUUID: String?
    /// Read-only info blob. BRSP only.
    public let infoCharacteristicUUID: String?

    /// BlueRadios serial-port profile, on units with a BlueRadios module.
    /// Reverse engineered in https://github.com/iafilius/123Tune-plus-Simulator.
    public static let brsp = SerialProfile(
        name: "BRSP",
        serviceUUID: "DA2B84F1-6279-48DE-BDC0-AFBEA0226079",
        rxCharacteristicUUID: "BF03260C-7205-4C25-AF43-93B1C299D159",
        txCharacteristicUUID: "18CDA784-4BD3-4370-85BB-BFED91EC86AF",
        modeCharacteristicUUID: "A87988B9-694C-479C-900E-95DFA6C00A24",
        infoCharacteristicUUID: "99564A02-DC01-4D3C-B04E-3BB1EF0571B2"
    )

    /// Nordic UART service, on units with a Raytac module. The official app
    /// subscribes to `tx` and writes to `rx`, with no mode switch.
    public static let nordicUART = SerialProfile(
        name: "Nordic UART",
        serviceUUID: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E",
        rxCharacteristicUUID: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E",
        txCharacteristicUUID: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E",
        modeCharacteristicUUID: nil,
        infoCharacteristicUUID: nil
    )

    /// Every profile a 123\TUNE+ can use, in the order a client looks for them.
    public static let all: [SerialProfile] = [.brsp, .nordicUART]
}

/// The manufacturer data a 123 unit advertises: company ID (little-endian),
/// one byte the official app skips, the device type, then a 2-byte serial
/// number. The company ID tells which Bluetooth module the unit has.
public struct TuneManufacturerData: Equatable, Sendable {
    public enum Module: Equatable, Sendable {
        case blueRadios
        case raytac

        public var name: String {
            switch self {
            case .blueRadios: "BlueRadios"
            case .raytac: "Raytac"
            }
        }

        /// The serial port this module offers.
        public var profile: SerialProfile {
            switch self {
            case .blueRadios: .brsp
            case .raytac: .nordicUART
            }
        }
    }

    public let companyID: UInt16
    public let module: Module
    /// 0 is a 123\TUNE, 1 and 5 are a 123\TUNE+ (BlueRadios and Raytac).
    /// Other values are other 123 products.
    public let deviceType: UInt8

    /// Nil unless the company ID is one the official app accepts.
    public init?(_ bytes: some Collection<UInt8>) {
        let b = Array(bytes)
        guard b.count >= 6 else { return nil }
        companyID = UInt16(b[0]) | UInt16(b[1]) << 8
        switch companyID {
        case 0x0085: module = .blueRadios // BlueRadios
        case 0x068A, 0x091A: module = .raytac // Raytac, Albertronic
        default: return nil
        }
        deviceType = b[3]
    }

    /// True for the device types the official 123\TUNE+ app lists.
    public var isTune: Bool { [0, 1, 5].contains(deviceType) }

    /// Product name as the official app shows it.
    public var productName: String {
        switch deviceType {
        case 0: "123\\TUNE"
        case 1, 5: "123\\TUNE+"
        case 2, 4, 6: "123\\SmartBMS"
        case 3: "123\\OFFGRID"
        default: "unknown 123 device (type \(deviceType))"
        }
    }
}

/// Requests a client can write to the `rx` characteristic.
public enum TuneCommand {
    /// Carriage return; the ignition echoes it back.
    public static let wake: [UInt8] = [0x0D]
    /// `v@\r`: firmware version plus voltage, temperature and pressure.
    /// The official app sends it once the live stream goes quiet, which is
    /// how it shows battery and temperature while the engine is off.
    public static let versionRequest: [UInt8] = Array("v@\r".utf8)

    // Tuning-mode commands change ignition timing on a running engine.
    // The dashboard never sends them; they exist for the simulator.
    public static let tuningToggle: UInt8 = 0x74      // 't'
    public static let tuningAdvanceUp: UInt8 = 0x61   // 'a'
    public static let tuningAdvanceDown: UInt8 = 0x72 // 'r'

    /// `$` keep-alive. Over Bluetooth the official app (8.2.5) sends it on
    /// connect before the first `\r`, every `keepAliveInterval`, after every
    /// `\r` it receives while the engine runs, and at the end of each command.
    public static let keepAlive: UInt8 = 0x24
    /// Seconds between the official app's timed keep-alives.
    public static let keepAliveInterval = 1.65

    /// `command` as the official app writes it, with a keep-alive at the end.
    public static func withKeepAlive(_ command: [UInt8]) -> [UInt8] {
        command + [keepAlive]
    }
}
