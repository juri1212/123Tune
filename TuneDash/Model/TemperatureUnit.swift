import Foundation

/// Unit for the temperature gauge. The ignition reports °C; the debug log stays in °C.
enum TemperatureUnit: String, CaseIterable, Identifiable {
    case celsius = "°C"
    case fahrenheit = "°F"

    /// UserDefaults key.
    static let storageKey = "temperature.unit"

    /// The iPhone's own temperature setting (Settings → General → Language & Region).
    static var localDefault: TemperatureUnit {
        UnitTemperature(forLocale: .current) == .fahrenheit ? .fahrenheit : .celsius
    }

    var id: Self { self }

    var symbol: String { rawValue }

    func value(celsius: Double) -> Double {
        switch self {
        case .celsius: celsius
        case .fahrenheit: celsius * 9 / 5 + 32
        }
    }
}
