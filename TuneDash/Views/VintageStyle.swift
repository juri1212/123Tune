import SwiftUI

/// Palette and materials for the classic British instrument look: cream bezels and
/// trim, charcoal faces, cream numerals and a cream centre disc.
enum Vintage {
    /// Cream-white used for numerals, ticks and the needle tip.
    static let ivory = Color(red: 0.93, green: 0.91, blue: 0.85)
    /// Charcoal dial face.
    static let faceLight = Color(white: 0.15)
    static let faceDark = Color(white: 0.07)
    /// Ink on the cream centre disc.
    static let ink = Color(white: 0.12)
    /// Indicator jewel red.
    static let ruby = Color(red: 0.95, green: 0.12, blue: 0.08)
    static let amber = Color(red: 1.0, green: 0.62, blue: 0.12)
    static let lamp = Color(red: 0.35, green: 0.9, blue: 0.4)

    static func font(_ size: CGFloat) -> Font {
        .custom("Futura-Medium", fixedSize: size)
    }

    static func font(_ style: Font.TextStyle, size: CGFloat) -> Font {
        .custom("Futura-Medium", size: size, relativeTo: style)
    }

    /// Cream tone `t` of the way from shadowed (0) to highlit (1).
    static func cream(_ t: Double) -> Color {
        Color(red: 0.66 + 0.34 * t, green: 0.62 + 0.36 * t, blue: 0.53 + 0.39 * t)
    }

    /// Glossy cream trim for bezels and edges: soft bands as the light runs round the ring.
    static let trimStops = Gradient(stops: [
        .init(color: cream(0.90), location: 0.00),
        .init(color: cream(0.45), location: 0.08),
        .init(color: cream(1.00), location: 0.17),
        .init(color: cream(0.30), location: 0.30),
        .init(color: cream(0.75), location: 0.42),
        .init(color: cream(0.20), location: 0.55),
        .init(color: cream(0.85), location: 0.64),
        .init(color: cream(0.40), location: 0.76),
        .init(color: cream(1.00), location: 0.86),
        .init(color: cream(0.90), location: 1.00),
    ])
    static let trim = AngularGradient(gradient: trimStops, center: .center)

    /// Cream centre disc, with a faint spun-finish sheen.
    static let discStops = Gradient(stops: [
        .init(color: cream(0.88), location: 0.00),
        .init(color: cream(0.74), location: 0.12),
        .init(color: cream(0.90), location: 0.27),
        .init(color: cream(0.72), location: 0.45),
        .init(color: cream(0.87), location: 0.62),
        .init(color: cream(0.71), location: 0.80),
        .init(color: cream(0.88), location: 1.00),
    ])
}

/// A black instrument plate with a thin cream edge, for tiles and badges.
struct TrimPlate<S: InsettableShape>: ViewModifier {
    let shape: S
    var lineWidth: CGFloat = 2.5

    func body(content: Content) -> some View {
        content
            .background(
                shape.fill(LinearGradient(colors: [Vintage.faceLight, Vintage.faceDark], startPoint: .top, endPoint: .bottom))
            )
            .overlay(shape.strokeBorder(Vintage.trim, lineWidth: lineWidth))
            .overlay(shape.inset(by: lineWidth).strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
    }
}

extension View {
    func trimPlate<S: InsettableShape>(_ shape: S, lineWidth: CGFloat = 2.5) -> some View {
        modifier(TrimPlate(shape: shape, lineWidth: lineWidth))
    }
}

/// A round glass indicator jewel, lit or dark.
struct Jewel: View {
    var color: Color
    var lit: Bool

    var body: some View {
        GeometryReader { proxy in
            let d = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().fill(Vintage.trim)
                Circle()
                    .fill(RadialGradient(
                        colors: lit ? [.white, color, color.opacity(0.75)] : [color.opacity(0.45), color.opacity(0.18), .black],
                        center: UnitPoint(x: 0.4, y: 0.38), startRadius: 0, endRadius: d * 0.45
                    ))
                    .padding(d * 0.14)
                Circle()
                    .fill(Color.white.opacity(lit ? 0.7 : 0.35))
                    .frame(width: d * 0.16, height: d * 0.16)
                    .offset(x: -d * 0.12, y: -d * 0.13)
            }
            .frame(width: d, height: d)
            .shadow(color: lit ? color.opacity(0.9) : .clear, radius: d * 0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Bordered button styled as a cream-ringed black plate with cream lettering.
struct TrimButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Vintage.ivory)
            .padding(.vertical, 12)
            .padding(.horizontal, 20)
            .trimPlate(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
