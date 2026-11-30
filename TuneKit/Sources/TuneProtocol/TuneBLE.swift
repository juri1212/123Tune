/// GATT layout of the 123\TUNE+ ignition.
///
/// The unit uses the BlueRadios serial-port profile (BRSP): a byte stream is
/// written to `rx` and received as notifications on `tx`. Reverse engineered in
/// https://github.com/iafilius/123Tune-plus-Simulator.
public enum TuneBLE {
    /// Local name the ignition advertises (one literal backslash).
    public static let advertisedName = "123\\TUNE+"

    /// BRSP service.
    public static let serviceUUID = "DA2B84F1-6279-48DE-BDC0-AFBEA0226079"
    /// Read-only BRSP info blob.
    public static let infoCharacteristicUUID = "99564A02-DC01-4D3C-B04E-3BB1EF0571B2"
    /// BRSP mode. Writing `dataMode` switches the link into serial data mode.
    public static let modeCharacteristicUUID = "A87988B9-694C-479C-900E-95DFA6C00A24"
    /// Client → ignition (write).
    public static let rxCharacteristicUUID = "BF03260C-7205-4C25-AF43-93B1C299D159"
    /// Ignition → client (notify). Live data and command responses arrive here.
    public static let txCharacteristicUUID = "18CDA784-4BD3-4370-85BB-BFED91EC86AF"

    public static let batteryServiceUUID = "180F"
    public static let batteryLevelCharacteristicUUID = "2A19"

    public static let dataMode: UInt8 = 0x01

    /// Value of the info characteristic as captured from a real unit.
    public static let infoValue: [UInt8] = [
        0x03, 0x00, 0x02, 0x18, 0x00, 0x1A, 0x00, 0x1C, 0x00,
        0x1D, 0x00, 0x1F, 0x00, 0x21, 0x00, 0x22, 0x00,
    ]
}

/// Requests a client can write to the `rx` characteristic.
public enum TuneCommand {
    /// Carriage return; the ignition echoes it back.
    public static let wake: [UInt8] = [0x0D]
    /// `v@\r`: firmware version plus voltage, temperature and pressure.
    public static let versionRequest: [UInt8] = Array("v@\r".utf8)

    // Tuning-mode commands change ignition timing on a running engine.
    // The dashboard never sends them; they exist for the simulator.
    public static let tuningToggle: UInt8 = 0x74      // 't'
    public static let tuningAdvanceUp: UInt8 = 0x61   // 'a'
    public static let tuningAdvanceDown: UInt8 = 0x72 // 'r'

    /// `$` keep-alive the official app pads its writes with.
    public static let keepAlive: UInt8 = 0x24
}
