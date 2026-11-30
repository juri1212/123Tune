import Foundation

/// Converts between raw frame bytes and engineering units.
///
/// Scales come from the simulator's reverse-engineered conversion functions,
/// which were checked against the official app's gauges.
public enum TuneScale {
    public static let rpmPerStep = 50.0
    public static let degreesPerStep = 0.2
    public static let temperatureOffset = 30.0
    public static let voltsPerStep = 14.1 / 64
    public static let ampsPerStep = 1.85 / 16

    public static func rpm(_ raw: UInt8) -> Double { Double(raw) * rpmPerStep }
    /// Degrees BTDC.
    public static func advance(_ raw: UInt8) -> Double { Double(raw) * degreesPerStep }
    /// Absolute manifold pressure in kPa (100 ≈ atmospheric).
    public static func pressure(_ raw: UInt8) -> Double { Double(raw) }
    /// °C.
    public static func temperature(_ raw: UInt8) -> Double { Double(raw) - temperatureOffset }
    public static func voltage(_ raw: UInt8) -> Double { Double(raw) * voltsPerStep }
    public static func current(_ raw: UInt8) -> Double { Double(raw) * ampsPerStep }

    // Inverses, rounded the way the original firmware port does.

    /// Truncates to 50 rpm.
    public static func encodeRPM(_ rpm: Double) -> UInt8 { clamp((rpm / rpmPerStep).rounded(.down)) }
    public static func encodeAdvance(_ degrees: Double) -> UInt8 {
        clamp(((degrees + 0.001) / degreesPerStep).rounded(.down))
    }
    public static func encodePressure(_ kPa: Double) -> UInt8 { clamp(kPa.rounded()) }
    public static func encodeTemperature(_ celsius: Double) -> UInt8 { clamp((celsius + temperatureOffset).rounded()) }
    public static func encodeVoltage(_ volts: Double) -> UInt8 { clamp((volts / voltsPerStep).rounded()) }
    public static func encodeCurrent(_ amps: Double) -> UInt8 { clamp((amps / ampsPerStep).rounded()) }

    private static func clamp(_ value: Double) -> UInt8 {
        guard value.isFinite else { return 0 }
        return UInt8(min(255, max(0, value)))
    }
}
