import SwiftUI

/// Palette and materials for the classic British instrument look: polished chrome
/// bezels, charcoal faces, cream numerals and a brushed silver centre disc.
enum Vintage {
    /// Cream-white used for numerals, ticks and the needle tip.
    static let ivory = Color(red: 0.93, green: 0.91, blue: 0.85)
    /// Charcoal dial face.
    static let faceLight = Color(white: 0.15)
    static let faceDark = Color(white: 0.07)
    /// Ink on the silver centre disc.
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

    /// Polished chrome: alternating bright and dark bands as reflections run round the ring.
    static let chromeStops = Gradient(stops: [
        .init(color: Color(white: 0.92), location: 0.00),
        .init(color: Color(white: 0.45), location: 0.08),
        .init(color: Color(white: 0.98), location: 0.17),
        .init(color: Color(white: 0.30), location: 0.30),
        .init(color: Color(white: 0.75), location: 0.42),
        .init(color: Color(white: 0.22), location: 0.55),
        .init(color: Color(white: 0.85), location: 0.64),
        .init(color: Color(white: 0.40), location: 0.76),
        .init(color: Color(white: 1.00), location: 0.86),
        .init(color: Color(white: 0.92), location: 1.00),
    ])
    static let chrome = AngularGradient(gradient: chromeStops, center: .center)

    /// Brushed / spun silver for the centre disc.
    static let silverStops = Gradient(stops: [
        .init(color: Color(white: 0.84), location: 0.00),
        .init(color: Color(white: 0.72), location: 0.12),
        .init(color: Color(white: 0.86), location: 0.27),
        .init(color: Color(white: 0.70), location: 0.45),
        .init(color: Color(white: 0.83), location: 0.62),
        .init(color: Color(white: 0.69), location: 0.80),
        .init(color: Color(white: 0.84), location: 1.00),
    ])
}

/// A black instrument plate with a thin polished-chrome edge, for tiles and badges.
struct ChromePlate<S: InsettableShape>: ViewModifier {
    let shape: S
    var lineWidth: CGFloat = 2.5

    func body(content: Content) -> some View {
        content
            .background(
                shape.fill(LinearGradient(colors: [Vintage.faceLight, Vintage.faceDark], startPoint: .top, endPoint: .bottom))
            )
            .overlay(shape.strokeBorder(Vintage.chrome, lineWidth: lineWidth))
            .overlay(shape.inset(by: lineWidth).strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
    }
}

extension View {
    func chromePlate<S: InsettableShape>(_ shape: S, lineWidth: CGFloat = 2.5) -> some View {
        modifier(ChromePlate(shape: shape, lineWidth: lineWidth))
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
                Circle().fill(Vintage.chrome)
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

/// Bordered button styled as a chrome-ringed black plate with cream lettering.
struct ChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Vintage.ivory)
            .padding(.vertical, 12)
            .padding(.horizontal, 20)
            .chromePlate(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
