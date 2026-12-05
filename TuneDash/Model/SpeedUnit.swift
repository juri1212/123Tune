import Foundation

/// Unit for the speed readout and recorded distances. GPX files always use m/s.
enum SpeedUnit: String, CaseIterable, Identifiable {
    case kilometersPerHour = "km/h"
    case milesPerHour = "mph"

    /// UserDefaults key.
    static let storageKey = "speed.unit"

    /// mph in the US and the UK, km/h elsewhere.
    static var localDefault: SpeedUnit {
        Locale.current.measurementSystem == .metric ? .kilometersPerHour : .milesPerHour
    }

    var id: Self { self }

    var symbol: String { rawValue }

    func speed(metersPerSecond: Double) -> Double {
        switch self {
        case .kilometersPerHour: metersPerSecond * 3.6
        case .milesPerHour: metersPerSecond * 3600 / 1609.344
        }
    }

    /// `5.2 km` or `3.2 mi`.
    func distance(meters: Double) -> String {
        switch self {
        case .kilometersPerHour: figure(meters: meters) + " km"
        case .milesPerHour: figure(meters: meters) + " mi"
        }
    }

    /// The distance without its unit: `5.2`.
    func figure(meters: Double) -> String {
        switch self {
        case .kilometersPerHour: String(format: "%.1f", meters / 1000)
        case .milesPerHour: String(format: "%.1f", meters / 1609.344)
        }
    }
}
