import CoreLocation
import Foundation

/// Distances the way a navigation display rounds them: "80 m", "350 m",
/// "1.2 km", "12 km", or feet, yards and miles where the locale drives in miles.
public enum RoadDistance {
    public static func format(_ meters: CLLocationDistance, locale: Locale = .autoupdatingCurrent) -> String {
        let meters = max(meters, 0)
        switch locale.measurementSystem {
        case .us: return imperial(meters, small: .feet, locale: locale)
        case .uk: return imperial(meters, small: .yards, locale: locale)
        default: return metric(meters, locale: locale)
        }
    }

    private static func metric(_ meters: Double, locale: Locale) -> String {
        if meters < 100 { return string(rounded(meters, to: 10), .meters, locale) }
        let short = rounded(meters, to: 50)
        if short < 1000 { return string(short, .meters, locale) }
        return long(meters / 1000, .kilometers, locale)
    }

    private static func imperial(_ meters: Double, small: UnitLength, locale: Locale) -> String {
        let miles = Measurement(value: meters, unit: UnitLength.meters).converted(to: .miles).value
        guard miles < 0.1 else { return long(miles, .miles, locale) }
        let value = Measurement(value: meters, unit: UnitLength.meters).converted(to: small).value
        let step: Double = small == .feet ? (value < 100 ? 10 : 50) : 10
        return string(rounded(value, to: step), small, locale)
    }

    /// One decimal below 10 ("1.2 km"), whole numbers above.
    private static func long(_ value: Double, _ unit: UnitLength, _ locale: Locale) -> String {
        string(value < 10 ? (value * 10).rounded() / 10 : value.rounded(), unit, locale)
    }

    private static func rounded(_ value: Double, to step: Double) -> Double {
        (value / step).rounded() * step
    }

    private static func string(_ value: Double, _ unit: UnitLength, _ locale: Locale) -> String {
        Measurement(value: value, unit: unit).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1)))
                .locale(locale)
        )
    }
}
