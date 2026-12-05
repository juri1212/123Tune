import SwiftUI
import UIKit

/// The car's paint, seen on the scuttle beyond the windscreen when a drive plays back.
/// Stored as `#RRGGBB`.
struct BodyColour: RawRepresentable, Equatable {
    var red: Double
    var green: Double
    var blue: Double

    /// UserDefaults key.
    static let storageKey = "cockpit.bodyColour"
    /// A period red.
    static let standard = BodyColour(red: 0.62, green: 0.06, blue: 0.05)

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// The colour as the picker hands it over, clamped to sRGB.
    init(_ color: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(red: Self.clamp(r), green: Self.clamp(g), blue: Self.clamp(b))
    }

    init?(rawValue: String) {
        let hex = rawValue.hasPrefix("#") ? rawValue.dropFirst() : Substring(rawValue)
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    var rawValue: String {
        let channels = [red, green, blue].map { Int(($0 * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channels[0], channels[1], channels[2])
    }

    var color: Color { Color(red: red, green: green, blue: blue) }

    /// Where the sky shows in the paint.
    var highlight: Color { scaled(1.3, plus: 0.06) }

    /// Towards the dash, out of the light.
    var shade: Color { scaled(0.48, plus: 0) }

    private func scaled(_ factor: Double, plus: Double) -> Color {
        Color(
            red: min(1, red * factor + plus),
            green: min(1, green * factor + plus),
            blue: min(1, blue * factor + plus)
        )
    }

    private static func clamp(_ value: CGFloat) -> Double {
        min(1, max(0, Double(value)))
    }
}
