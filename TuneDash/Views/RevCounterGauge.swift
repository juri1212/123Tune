import SwiftUI

/// Classic British-style rev counter: polished chrome bezel, charcoal face with cream
/// numerals (×100 r/min), a silver centre disc with a hatched red sector, a drum counter
/// for the exact rpm, a red tell-tale needle for the peak and a jewel that lights at the
/// redline.
struct RevCounterGauge: View {
    var rpm: Double
    var maxRPM: Double
    var redline: Double
    var peakRPM: Double
    var isLive: Bool

    static let startAngle = 135.0
    static let sweep = 270.0

    private var shownRPM: Double { isLive ? rpm : 0 }
    private var overRedline: Bool { isLive && rpm >= redline }
    private var needleAnimation: Animation { .interpolatingSpring(stiffness: 170, damping: 18) }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let r = size / 2
            ZStack {
                Dial(maxRPM: maxRPM, redline: redline)
                DrumCounter(value: isLive ? Int(max(rpm, 0)) : nil, digits: maxRPM >= 10_000 ? 5 : 4, r: r)
                    .offset(y: r * 0.19)
                Jewel(color: Vintage.ruby, lit: overRedline)
                    .frame(width: r * 0.14, height: r * 0.14)
                    .offset(y: r * Dial.jewelY)
                    .animation(.easeInOut(duration: 0.12), value: overRedline)
                if peakRPM > 0 { telltale(r) }
                needle(r)
                hub(r)
                glass(r)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rev counter")
        .accessibilityValue(isLive ? "\(Int(rpm)) rpm" : "No data")
    }

    private func fraction(_ value: Double) -> Double {
        guard maxRPM > 0 else { return 0 }
        return min(max(value / maxRPM, 0), 1)
    }

    private func angle(_ value: Double) -> Angle {
        .degrees(Self.startAngle + Self.sweep * fraction(value))
    }

    /// Thin red peak-hold needle that stays where the main needle last peaked.
    private func telltale(_ r: CGFloat) -> some View {
        NeedleShape(tail: 0.05, root: 0.012, tip: 0.006, length: 0.8)
            .fill(Vintage.ruby.opacity(0.9))
            .frame(width: 2 * r, height: 2 * r)
            .shadow(color: .black.opacity(0.5), radius: r * 0.01, x: r * 0.01, y: r * 0.015)
            .rotationEffect(angle(peakRPM))
            .animation(.easeOut(duration: 0.25), value: peakRPM)
    }

    /// Black-rooted needle with a cream pointer, as on the period instruments.
    private func needle(_ r: CGFloat) -> some View {
        NeedleShape(tail: 0.06, root: 0.026, tip: 0.013, length: 0.84)
            .fill(LinearGradient(
                stops: [
                    .init(color: Vintage.ink, location: 0),
                    .init(color: Vintage.ink, location: 0.71),
                    .init(color: Vintage.ivory, location: 0.71),
                    .init(color: Vintage.ivory, location: 1),
                ],
                startPoint: .leading, endPoint: .trailing
            ))
            .frame(width: 2 * r, height: 2 * r)
            .shadow(color: .black.opacity(0.6), radius: r * 0.012, x: r * 0.012, y: r * 0.02)
            .rotationEffect(angle(shownRPM))
            .animation(needleAnimation, value: shownRPM)
    }

    /// Black collar under a spun-aluminium cap.
    private func hub(_ r: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.2), Color(white: 0.04)], center: .center, startRadius: 0, endRadius: r * 0.14))
                .frame(width: r * 0.27, height: r * 0.27)
            Circle()
                .fill(AngularGradient(
                    stops: [
                        .init(color: Color(white: 0.95), location: 0.00),
                        .init(color: Color(white: 0.55), location: 0.20),
                        .init(color: Color(white: 0.80), location: 0.38),
                        .init(color: Color(white: 0.40), location: 0.58),
                        .init(color: Color(white: 0.88), location: 0.78),
                        .init(color: Color(white: 0.95), location: 1.00),
                    ],
                    center: .center,
                    angle: .degrees(-60)
                ))
                .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: max(1, r * 0.006)))
                .frame(width: r * 0.21, height: r * 0.21)
                .shadow(color: .black.opacity(0.55), radius: r * 0.02, x: r * 0.01, y: r * 0.02)
        }
    }

    /// Faint reflection on the glass.
    private func glass(_ r: CGFloat) -> some View {
        Circle()
            .fill(LinearGradient(
                colors: [.white.opacity(0.09), .white.opacity(0.02), .clear],
                startPoint: .topLeading, endPoint: .center
            ))
            .frame(width: 2 * r * Dial.faceRadius, height: 2 * r * Dial.faceRadius)
            .allowsHitTesting(false)
    }
}

/// Static instrument: bezel, face, ticks, numerals, centre disc and printing.
private struct Dial: View {
    let maxRPM: Double
    let redline: Double

    /// Radii as fractions of the gauge radius.
    static let faceRadius: CGFloat = 0.9
    static let discRadius: CGFloat = 0.42
    static let jewelY: CGFloat = 0.72

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)

            drawBezel(&context, c, r)
            drawFace(&context, c, r)
            drawScale(&context, c, r)
            drawDisc(&context, c, r)
            drawJewelLabel(&context, c, r)
        }
    }

    private func drawBezel(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let outer = circle(c, r)
        context.fill(outer, with: .conicGradient(Vintage.chromeStops, center: c, angle: .degrees(-90)))
        // Roll the edges over so the ring reads as a rounded, polished rim.
        context.stroke(circle(c, r * 0.985), with: .color(.white.opacity(0.35)), lineWidth: r * 0.012)
        context.stroke(circle(c, r * 0.995), with: .color(.black.opacity(0.6)), lineWidth: r * 0.01)
        context.fill(circle(c, r * (Self.faceRadius + 0.018)), with: .color(Color(white: 0.02)))
    }

    private func drawFace(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let face = circle(c, r * Self.faceRadius)
        context.fill(face, with: .radialGradient(
            Gradient(colors: [Vintage.faceLight, Vintage.faceDark]),
            center: CGPoint(x: c.x, y: c.y - r * 0.1), startRadius: 0, endRadius: r * Self.faceRadius
        ))
        // Shadow cast by the bezel onto the face.
        context.fill(face, with: .radialGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0.86),
                .init(color: .black.opacity(0.6), location: 1),
            ]),
            center: c, startRadius: 0, endRadius: r * Self.faceRadius
        ))
    }

    private func drawScale(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        // Wider scales get smaller numerals so three-digit labels still fit.
        let numeralSize = r * 0.15 * min(1, (8000 / max(maxRPM, 1)).squareRoot())

        for value in stride(from: 0.0, through: maxRPM, by: 500) {
            let major = value.truncatingRemainder(dividingBy: 1000) == 0
            let a = angle(value)

            // Short rectangular bar ticks near the rim.
            let length = r * (major ? 0.075 : 0.055)
            let width = r * (major ? 0.032 : 0.026)
            var bar = context
            bar.translateBy(x: c.x, y: c.y)
            bar.rotate(by: a)
            let outer = r * 0.85
            bar.fill(
                Path(roundedRect: CGRect(x: outer - length, y: -width / 2, width: length, height: width), cornerRadius: width * 0.2),
                with: .color(Vintage.ivory.opacity(major ? 0.95 : 0.85))
            )

            if major {
                let numeral = Text("\(Int(value / 100))")
                    .font(Vintage.font(numeralSize))
                    .foregroundStyle(Vintage.ivory)
                context.draw(numeral, at: point(c, r * 0.645, a.radians))
            }
        }
    }

    private func drawDisc(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let disc = circle(c, r * Self.discRadius)
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.7), radius: r * 0.03))
            layer.fill(disc, with: .conicGradient(Vintage.silverStops, center: c, angle: .degrees(-90)))
        }
        context.fill(disc, with: .radialGradient(
            Gradient(colors: [.white.opacity(0.18), .clear]),
            center: CGPoint(x: c.x - r * 0.12, y: c.y - r * 0.15), startRadius: 0, endRadius: r * 0.4
        ))
        context.stroke(disc, with: .color(.black.opacity(0.35)), lineWidth: max(1, r * 0.006))

        // Hatched danger sector from the redline to the end of the scale.
        if redline < maxRPM {
            let inner = r * 0.25
            let outer = r * 0.385
            var sector = Path()
            sector.addArc(center: c, radius: outer, startAngle: angle(redline), endAngle: angle(maxRPM), clockwise: false)
            sector.addArc(center: c, radius: inner, startAngle: angle(maxRPM), endAngle: angle(redline), clockwise: true)
            sector.closeSubpath()

            var hatch = context
            hatch.clip(to: sector)
            let spacing = r * 0.024
            var lines = Path()
            var x = -outer * 2
            while x < outer * 2 {
                lines.move(to: CGPoint(x: c.x + x, y: c.y - outer))
                lines.addLine(to: CGPoint(x: c.x + x + outer * 2, y: c.y + outer))
                x += spacing
            }
            hatch.stroke(lines, with: .color(Vintage.ink), lineWidth: max(0.75, r * 0.006))
            context.stroke(sector, with: .color(Vintage.ink), lineWidth: max(1, r * 0.01))
        }

        context.draw(
            Text("TUNEDASH")
                .font(.system(size: r * 0.05, weight: .medium, design: .serif))
                .tracking(r * 0.008)
                .foregroundStyle(Vintage.ink.opacity(0.85)),
            at: CGPoint(x: c.x, y: c.y - r * 0.27)
        )
        context.draw(
            Text("RPM")
                .font(Vintage.font(r * 0.085))
                .tracking(r * 0.01)
                .foregroundStyle(Vintage.ink),
            at: CGPoint(x: c.x, y: c.y + r * 0.3)
        )
        context.draw(
            Text("X100")
                .font(Vintage.font(r * 0.042))
                .tracking(r * 0.004)
                .foregroundStyle(Vintage.ink.opacity(0.85)),
            at: CGPoint(x: c.x, y: c.y + r * 0.37)
        )
    }

    /// "SHIFT" printed in an arc over the warning jewel.
    private func drawJewelLabel(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let center = CGPoint(x: c.x, y: c.y + r * Self.jewelY)
        let radius = r * 0.105
        let tracking = r * 0.006
        let letters = "SHIFT".map {
            context.resolve(Text(String($0)).font(Vintage.font(r * 0.04)).foregroundStyle(Vintage.ivory.opacity(0.9)))
        }
        let widths = letters.map { $0.measure(in: CGSize(width: r, height: r)).width + tracking }
        var arc = -widths.reduce(0, +) / 2
        for (letter, width) in zip(letters, widths) {
            let theta = -Double.pi / 2 + Double((arc + width / 2) / radius)
            var ctx = context
            ctx.translateBy(x: center.x + radius * cos(theta), y: center.y + radius * sin(theta))
            ctx.rotate(by: .radians(theta + .pi / 2))
            ctx.draw(letter, at: .zero, anchor: .bottom)
            arc += width
        }
    }

    private func angle(_ value: Double) -> Angle {
        .degrees(RevCounterGauge.startAngle + RevCounterGauge.sweep * min(max(value / maxRPM, 0), 1))
    }

    private func circle(_ c: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius))
    }

    private func point(_ c: CGPoint, _ radius: CGFloat, _ radians: Double) -> CGPoint {
        CGPoint(x: c.x + radius * cos(radians), y: c.y + radius * sin(radians))
    }
}

/// Odometer-style drum counter showing the exact rpm; the last drum is light, like a
/// tenths wheel. Shows dashes when there is no data.
private struct DrumCounter: View {
    let value: Int?
    let digits: Int
    let r: CGFloat

    private var characters: [String] {
        guard let value else { return Array(repeating: "–", count: digits) }
        let clamped = min(value, Int(pow(10, Double(digits))) - 1)
        return String(format: "%0\(digits)d", clamped).map(String.init)
    }

    var body: some View {
        HStack(spacing: r * 0.008) {
            ForEach(Array(characters.enumerated()), id: \.offset) { index, character in
                let last = index == digits - 1
                Text(character)
                    .font(Vintage.font(r * 0.075))
                    .foregroundStyle(last ? Vintage.ink : Vintage.ivory)
                    .contentTransition(.numericText())
                    .frame(width: r * 0.066, height: r * 0.095)
                    .background(
                        LinearGradient(
                            colors: last
                                ? [Color(white: 0.55), Vintage.ivory, Color(white: 0.55)]
                                : [Color(white: 0.0), Color(white: 0.16), Color(white: 0.0)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .clipped()
            }
        }
        .padding(r * 0.008)
        .background(Color.black)
        .overlay(Rectangle().stroke(Color(white: 0.4), lineWidth: max(1, r * 0.006)))
        .animation(.easeOut(duration: 0.12), value: characters)
    }
}

/// Needle pointing right (0°) from the centre of its frame. Lengths are fractions of the
/// frame radius.
private nonisolated struct NeedleShape: Shape {
    var tail: CGFloat
    var root: CGFloat
    var tip: CGFloat
    var length: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        var path = Path()
        path.move(to: CGPoint(x: c.x - r * tail, y: c.y - r * root))
        path.addLine(to: CGPoint(x: c.x + r * length, y: c.y - r * tip))
        path.addQuadCurve(to: CGPoint(x: c.x + r * length, y: c.y + r * tip), control: CGPoint(x: c.x + r * (length + tip * 1.5), y: c.y))
        path.addLine(to: CGPoint(x: c.x - r * tail, y: c.y + r * root))
        path.closeSubpath()
        return path
    }
}

#Preview("Cruising") {
    RevCounterGauge(rpm: 3250, maxRPM: 6000, redline: 5000, peakRPM: 4400, isLive: true)
        .padding()
        .background(Color.black)
}

#Preview("Over redline") {
    RevCounterGauge(rpm: 5300, maxRPM: 6000, redline: 5000, peakRPM: 5450, isLive: true)
        .padding()
        .background(Color.black)
}

#Preview("8000 scale, no data") {
    RevCounterGauge(rpm: 0, maxRPM: 8000, redline: 5500, peakRPM: 0, isLive: false)
        .padding()
        .background(Color.black)
}
