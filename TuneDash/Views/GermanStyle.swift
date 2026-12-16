import SwiftUI

/// Drawing for the German look, after the instruments of late-1950s German sports cars: a
/// thin polished chrome ring, a matt black face, pale green ticks and upright figures in a
/// DIN face, a green ring round the centre, printed green and red bands on the rev counter,
/// and a slim white needle on a chrome cone. Radii and offsets are fractions of the gauge
/// radius.
enum German {
    /// The pale green of the figures, ticks and printing.
    static let green = Color(red: 0.45, green: 0.84, blue: 0.66)
    static let red = Color(red: 0.88, green: 0.16, blue: 0.12)
    static let needle = Color(red: 0.97, green: 0.96, blue: 0.92)

    /// Figures and printing: DIN, the German standard lettering of the instruments.
    static func font(_ size: CGFloat) -> Font {
        .custom("DINAlternate-Bold", fixedSize: size)
    }

    static let bezelInner: CGFloat = 0.935
    static let faceRadius: CGFloat = 0.905
    static let tickOuter: CGFloat = 0.87
    static let numeralRadius: CGFloat = 0.665
    /// The thin green ring round the centre.
    static let ringRadius: CGFloat = 0.43
    static let bandInner: CGFloat = 0.455
    static let bandOuter: CGFloat = 0.545

    // MARK: - Dial

    /// Thin chrome ring, black flange and the matt face.
    static func drawCase(
        _ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat,
        faceRadius: CGFloat = faceRadius, bezelInner: CGFloat = bezelInner
    ) {
        InstrumentCase.drawBezel(&context, center: c, radius: r, faceRadius: faceRadius, bezelInner: bezelInner)
        drawFace(&context, c, r, faceRadius: faceRadius)
    }

    /// Matt black, a shade lighter in the middle, darker under the ring.
    static func drawFace(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat, faceRadius: CGFloat) {
        let face = circle(c, r * faceRadius)
        context.fill(face, with: .radialGradient(
            Gradient(colors: [Color(white: 0.09), Color(white: 0.045)]),
            center: CGPoint(x: c.x, y: c.y - r * 0.08), startRadius: 0, endRadius: r * faceRadius
        ))
        context.fill(face, with: .radialGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0.9),
                .init(color: .black.opacity(0.75), location: 1),
            ]),
            center: c, startRadius: 0, endRadius: r * faceRadius
        ))
    }

    /// Ticks along the rim, longer at the figures, and the figures upright inside them.
    /// Zero gets a tick but no figure.
    static func drawScale(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ scale: Chronometric.Scale) {
        guard scale.maximum > 0, scale.minorStep > 0, scale.majorStep > 0 else { return }
        let tolerance = scale.minorStep / 100
        func isMajor(_ value: Double) -> Bool {
            let remainder = value.truncatingRemainder(dividingBy: scale.majorStep)
            return remainder < tolerance || scale.majorStep - remainder < tolerance
        }

        var minor = Path(), major = Path()
        for value in stride(from: 0.0, through: scale.maximum + tolerance, by: scale.minorStep) {
            let a = scale.angle(value).radians
            let inner = tickOuter - (isMajor(value) ? 0.1 : 0.055)
            var tick = Path()
            tick.move(to: Chronometric.point(c, r * inner, a))
            tick.addLine(to: Chronometric.point(c, r * tickOuter, a))
            if isMajor(value) { major.addPath(tick) } else { minor.addPath(tick) }
        }
        context.stroke(minor, with: .color(green.opacity(0.9)), style: StrokeStyle(lineWidth: max(0.6, r * 0.014), lineCap: .butt))
        context.stroke(major, with: .color(green), style: StrokeStyle(lineWidth: max(0.8, r * 0.026), lineCap: .butt))

        let values = stride(from: scale.majorStep, through: scale.maximum + tolerance, by: scale.majorStep).map { $0 }
        let labels = values.map { "\(Int(($0 / scale.numeralDivisor).rounded()))" }
        // Shrunk on crowded scales so neighbours never touch.
        let spacing = numeralRadius * CGFloat(Chronometric.sweep * .pi / 180) * CGFloat(scale.majorStep / scale.maximum)
        let widest = CGFloat(labels.map(\.count).max() ?? 1) * 0.56
        let size = r * min(0.17, 0.85 * spacing / widest)
        // Each figure as close to its tick as its box allows: wide figures at the sides
        // move further in than at the top.
        let clearance = r * (tickOuter - 0.13)
        for (value, label) in zip(values, labels) {
            let figure = context.resolve(Text(verbatim: label).font(font(size)).foregroundStyle(green))
            let box = figure.measure(in: CGSize(width: r, height: r))
            let a = scale.angle(value).radians
            let reach = abs(cos(a)) * box.width / 2 + abs(sin(a)) * box.height * 0.4
            context.draw(figure, at: Chronometric.point(c, min(r * numeralRadius, clearance - reach), a))
        }
    }

    /// A printed band between two values of the scale: thin concentric lines, as on the
    /// period dials, over a fill when it's `solid`.
    static func drawBand(
        _ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ scale: Chronometric.Scale,
        from: Double, to: Double, color: Color, solid: Bool = false
    ) {
        guard to > from else { return }
        let start = scale.angle(from), end = scale.angle(to)
        if solid {
            var sector = Path()
            sector.addArc(center: c, radius: r * bandOuter, startAngle: start, endAngle: end, clockwise: false)
            sector.addArc(center: c, radius: r * bandInner, startAngle: end, endAngle: start, clockwise: true)
            sector.closeSubpath()
            context.fill(sector, with: .color(color.opacity(0.85)))
        }
        let lines = 7
        var arcs = Path()
        for step in 0..<lines {
            let radius = r * (bandInner + (bandOuter - bandInner) * CGFloat(step) / CGFloat(lines - 1))
            arcs.move(to: Chronometric.point(c, radius, start.radians))
            arcs.addArc(center: c, radius: radius, startAngle: start, endAngle: end, clockwise: false)
        }
        let ink = solid ? Color.black.opacity(0.35) : color
        context.stroke(arcs, with: .color(ink), style: StrokeStyle(lineWidth: max(0.5, r * 0.007), lineJoin: .round))
    }

    /// The thin green ring round the centre.
    static func drawRing(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        context.stroke(circle(c, r * ringRadius), with: .color(green.opacity(0.85)), lineWidth: max(0.6, r * 0.011))
    }

    /// Lines of printing one above the other, the first centred at `y`.
    static func drawLegend(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ lines: [String], y: CGFloat, size: CGFloat = 0.085) {
        for (index, line) in lines.enumerated() {
            context.draw(
                Text(verbatim: line)
                    .font(font(r * size))
                    .tracking(r * 0.008)
                    .foregroundStyle(green),
                at: CGPoint(x: c.x, y: c.y + r * (y + CGFloat(index) * size * 1.2))
            )
        }
    }

    /// The dial name in small capitals, shrunk to fit `width`.
    static func drawDialName(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat, _ dialName: String, y: CGFloat, width: CGFloat = 0.5) {
        let name = dialName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let lettering = context.resolve(
            Text(verbatim: name)
                .font(font(r * 0.06))
                .tracking(r * 0.01)
                .foregroundStyle(needle.opacity(0.75))
        )
        let natural = lettering.measure(in: CGSize(width: CGFloat.infinity, height: r)).width
        let fit = min(1, r * width / max(natural, 1))
        var printing = context
        printing.translateBy(x: c.x, y: c.y + r * y)
        printing.scaleBy(x: fit, y: fit)
        printing.draw(lettering, at: .zero)
    }

    static func circle(_ c: CGPoint, _ radius: CGFloat) -> Path {
        InstrumentCase.circle(c, radius)
    }
}

// MARK: - Moving parts

extension German {
    /// Slim white needle with a short dark tail, reaching into the ticks. Fills a square
    /// frame of side `2 r` and turns about its centre.
    struct Needle: View {
        var degrees: Double
        var r: CGFloat
        var length: CGFloat = 0.84
        var animation: Animation = .interpolatingSpring(stiffness: 170, damping: 18)

        var body: some View {
            NeedleShape(tail: 0.16, root: 0.022, tip: 0.011, length: length)
                .fill(LinearGradient(
                    stops: [
                        .init(color: Color(white: 0.08), location: 0),
                        .init(color: Color(white: 0.08), location: 0.53),
                        .init(color: German.needle, location: 0.53),
                        .init(color: German.needle, location: 1),
                    ],
                    startPoint: .leading, endPoint: .trailing
                ))
                .frame(width: 2 * r, height: 2 * r)
                .shadow(color: .black.opacity(0.7), radius: r * 0.012, x: r * 0.01, y: r * 0.018)
                .rotationEffect(.degrees(degrees))
                .animation(animation, value: degrees)
        }
    }

    /// A polished chrome cone over the needle's pivot.
    struct Hub: View {
        var r: CGFloat
        var size: CGFloat = 0.2

        var body: some View {
            Circle()
                .fill(AngularGradient(
                    gradient: Vintage.chromeStops, center: .center, angle: .degrees(-60)
                ))
                .overlay(
                    Circle().fill(RadialGradient(
                        colors: [.white.opacity(0.85), Vintage.chrome(0.6).opacity(0.6), .clear],
                        center: UnitPoint(x: 0.42, y: 0.4), startRadius: 0, endRadius: r * size * 0.32
                    ))
                )
                .overlay(Circle().stroke(Color.black.opacity(0.55), lineWidth: max(0.6, r * 0.006)))
                .frame(width: r * size, height: r * size)
                .shadow(color: .black.opacity(0.6), radius: r * 0.02, x: r * 0.01, y: r * 0.02)
        }
    }

    /// A small round warning lamp in a chrome rim, `x` and `y` out from the centre.
    struct Lamp: View {
        var color: Color
        var lit: Bool
        var r: CGFloat
        var x: CGFloat
        var y: CGFloat

        var body: some View {
            Jewel(color: color, lit: lit, rim: AnyShapeStyle(AngularGradient(gradient: Vintage.chromeStops, center: .center)))
                .frame(width: r * 0.1, height: r * 0.1)
                .offset(x: r * x, y: r * y)
                .animation(.easeInOut(duration: 0.12), value: lit)
        }
    }

    /// Faint reflection on the glass.
    struct Glass: View {
        var r: CGFloat
        var faceRadius: CGFloat = German.faceRadius

        var body: some View {
            Circle()
                .fill(LinearGradient(
                    colors: [.white.opacity(0.09), .white.opacity(0.02), .clear],
                    startPoint: .topLeading, endPoint: .center
                ))
                .frame(width: 2 * r * faceRadius, height: 2 * r * faceRadius)
                .allowsHitTesting(false)
        }
    }
}
