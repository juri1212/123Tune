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
    /// Demo mode's lamp, so the simulated engine is never taken for the car.
    static let demo = Color(red: 0.62, green: 0.55, blue: 1.0)

    static func font(_ size: CGFloat) -> Font {
        .custom("Futura-Medium", fixedSize: size)
    }

    static func font(_ style: Font.TextStyle, size: CGFloat) -> Font {
        .custom("Futura-Medium", size: size, relativeTo: style)
    }

    /// Off-white of the rev counter's numerals, ticks and needle tip.
    static let dialWhite = Color(red: 0.91, green: 0.90, blue: 0.85)
    /// Silver-white centre disc of the rev counter.
    static let discLight = Color(red: 0.94, green: 0.93, blue: 0.89)
    static let discShade = Color(red: 0.84, green: 0.83, blue: 0.79)

    /// Printing on the rev counter dial (RPM, ×100, SHIFT): Gill Sans, as on British
    /// instruments of the period.
    static func dialFont(_ size: CGFloat, light: Bool = false) -> Font {
        .custom(light ? "GillSans" : "GillSans-SemiBold", fixedSize: size)
    }

    /// The maker's name on the centre disc: a serif squeezed to `makerCondensing` of its
    /// width, like the narrow serif capitals of the Smiths mark.
    static func makerFont(_ size: CGFloat) -> Font {
        .custom("TimesNewRomanPSMT", fixedSize: size)
    }

    static let makerCondensing: CGFloat = 0.64

    /// Polished chrome tone `t` of the way from a dark reflection (0) to a highlight (1).
    static func chrome(_ t: Double) -> Color {
        Color(red: 0.13 + 0.85 * t, green: 0.14 + 0.85 * t, blue: 0.16 + 0.83 * t)
    }

    /// Polished chrome for the rev counter bezel: hard bright and dark bands, as the room
    /// reflects round a curved rim.
    static let chromeStops = Gradient(stops: [
        .init(color: chrome(0.92), location: 0.00),
        .init(color: chrome(0.45), location: 0.05),
        .init(color: chrome(1.00), location: 0.12),
        .init(color: chrome(0.30), location: 0.21),
        .init(color: chrome(0.70), location: 0.31),
        .init(color: chrome(0.18), location: 0.43),
        .init(color: chrome(0.85), location: 0.53),
        .init(color: chrome(0.35), location: 0.62),
        .init(color: chrome(0.95), location: 0.71),
        .init(color: chrome(0.25), location: 0.81),
        .init(color: chrome(0.80), location: 0.90),
        .init(color: chrome(0.92), location: 1.00),
    ])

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
    /// Polished chrome edging, for plates in the German look.
    static let chromeTrim = AngularGradient(gradient: chromeStops, center: .center)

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

/// Drawing shared by the round instruments: the chrome bezel and the charcoal face inside it.
enum InstrumentCase {
    /// Polished chrome ring from `r` in to `bezelInner`, then a black flange down to the
    /// face. Both radii are fractions of `r`; the flange defaults to a thin one.
    static func drawBezel(
        _ context: inout GraphicsContext, center c: CGPoint, radius r: CGFloat,
        faceRadius: CGFloat, bezelInner: CGFloat? = nil
    ) {
        let inner = bezelInner ?? faceRadius + 0.03
        let ring = 1 - inner
        let outer = circle(c, r)
        context.fill(outer, with: .conicGradient(Vintage.chromeStops, center: c, angle: .degrees(-90)))
        // Rolled profile: dark where the rim turns away at both edges, a soft bright crown.
        context.fill(outer, with: .radialGradient(
            Gradient(stops: [
                .init(color: .black.opacity(0.55), location: inner),
                .init(color: .clear, location: inner + 0.25 * ring),
                .init(color: .white.opacity(0.22), location: inner + 0.57 * ring),
                .init(color: .clear, location: inner + 0.82 * ring),
                .init(color: .black.opacity(0.6), location: 1),
            ]),
            center: c, startRadius: 0, endRadius: r
        ))
        context.stroke(circle(c, r * 0.997), with: .color(.black.opacity(0.6)), lineWidth: max(1, r * 0.006))

        // Black inner flange between the bezel and the dial.
        context.fill(circle(c, r * inner), with: .radialGradient(
            Gradient(colors: [Color(white: 0.02), Color(white: 0.09)]),
            center: c, startRadius: r * faceRadius, endRadius: r * inner
        ))
        context.stroke(circle(c, r * (inner - 0.004)), with: .color(.white.opacity(0.12)), lineWidth: max(0.5, r * 0.004))
    }

    /// Charcoal face, lighter towards the top, with the bezel's shadow round its edge.
    static func drawFace(_ context: inout GraphicsContext, center c: CGPoint, radius r: CGFloat, faceRadius: CGFloat) {
        let face = circle(c, r * faceRadius)
        context.fill(face, with: .radialGradient(
            Gradient(colors: [Vintage.faceLight, Vintage.faceDark]),
            center: CGPoint(x: c.x, y: c.y - r * 0.1), startRadius: 0, endRadius: r * faceRadius
        ))
        context.fill(face, with: .radialGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0.86),
                .init(color: .black.opacity(0.6), location: 1),
            ]),
            center: c, startRadius: 0, endRadius: r * faceRadius
        ))
    }

    static func circle(_ c: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius))
    }
}

/// A black instrument plate with a thin edge, for tiles and badges: cream in the British
/// look, polished chrome like the instrument rings in the German one.
struct TrimPlate<S: InsettableShape>: ViewModifier {
    let shape: S
    var lineWidth: CGFloat = 2.5
    @Environment(\.dashLook) private var look

    func body(content: Content) -> some View {
        content
            .background(
                shape.fill(LinearGradient(colors: [Vintage.faceLight, Vintage.faceDark], startPoint: .top, endPoint: .bottom))
            )
            .overlay(shape.strokeBorder(look == .german ? Vintage.chromeTrim : Vintage.trim, lineWidth: lineWidth))
            .overlay(shape.inset(by: lineWidth).strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
    }
}

extension View {
    func trimPlate<S: InsettableShape>(_ shape: S, lineWidth: CGFloat = 2.5) -> some View {
        modifier(TrimPlate(shape: shape, lineWidth: lineWidth))
    }
}

/// A round glass indicator jewel, lit or dark, in a cream ring unless given another `rim`.
struct Jewel: View {
    var color: Color
    var lit: Bool
    var rim = AnyShapeStyle(Vintage.trim)

    var body: some View {
        GeometryReader { proxy in
            let d = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().fill(rim)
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

/// Bordered button styled as a cream-ringed black plate with cream lettering. A
/// `prominent` one is a cream plate with dark lettering, for the main action.
struct TrimButtonStyle: ButtonStyle {
    var prominent = false

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .padding(.vertical, 12)
            .padding(.horizontal, 20)
        if prominent {
            label
                .foregroundStyle(Vintage.ink)
                .background(Capsule().fill(LinearGradient(colors: [Vintage.cream(1), Vintage.cream(0.62)], startPoint: .top, endPoint: .bottom)))
                .overlay(Capsule().strokeBorder(Color.black.opacity(0.45), lineWidth: 1))
                .shadow(color: Vintage.cream(0.8).opacity(0.25), radius: 10)
                .opacity(configuration.isPressed ? 0.75 : 1)
        } else {
            label
                .foregroundStyle(Vintage.ivory)
                .trimPlate(Capsule())
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

/// The near-black behind the dashboard and the launch screen, a little lighter in the middle.
struct DashBackground: View {
    var body: some View {
        RadialGradient(
            colors: [Color(red: 0.09, green: 0.09, blue: 0.11), Color(red: 0.02, green: 0.02, blue: 0.03)],
            center: .center, startRadius: 0, endRadius: 700
        )
        .ignoresSafeArea()
    }
}
