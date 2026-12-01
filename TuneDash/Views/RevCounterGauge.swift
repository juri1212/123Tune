import SwiftUI

/// Rev counter modelled on a 1950s Smiths chronometric instrument: polished chrome bezel,
/// dished charcoal face with squared off-white numerals (×100 r/min), a silver-white centre
/// disc carrying the maker's name and a ladder-hatched danger sector, and a chrome hub cap.
/// A red tell-tale needle holds the peak and a jewel lights at the redline. With no data the
/// needle drops back below zero onto its stop pin, like an instrument with the ignition off.
struct RevCounterGauge: View {
    var rpm: Double
    var maxRPM: Double
    var redline: Double
    var peakRPM: Double
    var isLive: Bool
    /// Printed where the maker's name goes; empty for a plain dial.
    var dialName: String = Self.defaultDialName

    static let defaultDialName = "TUNEDASH"
    static let dialNameLimit = 20

    static let startAngle = 135.0
    static let sweep = 270.0
    /// Where the needle lies on its stop pin, below zero.
    static let restAngle = startAngle - 9

    private var overRedline: Bool { isLive && rpm >= redline }
    private var needleDegrees: Double { isLive ? degrees(rpm) : Self.restAngle }
    private var needleAnimation: Animation { .interpolatingSpring(stiffness: 170, damping: 18) }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let r = size / 2
            ZStack {
                Dial(maxRPM: maxRPM, redline: redline, dialName: dialName)
                Jewel(color: Vintage.ruby, lit: overRedline, rim: AnyShapeStyle(LinearGradient(
                    colors: [Color(white: 0.2), Color(white: 0.02)], startPoint: .top, endPoint: .bottom
                )))
                .frame(width: r * Dial.jewelSize, height: r * Dial.jewelSize)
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

    private func degrees(_ value: Double) -> Double {
        guard maxRPM > 0 else { return Self.startAngle }
        return Self.startAngle + Self.sweep * min(max(value / maxRPM, 0), 1)
    }

    /// Thin red peak-hold needle that stays where the main needle last peaked.
    private func telltale(_ r: CGFloat) -> some View {
        NeedleShape(tail: 0, root: 0.01, tip: 0.005, length: 0.7)
            .fill(Vintage.ruby.opacity(0.9))
            .frame(width: 2 * r, height: 2 * r)
            .shadow(color: .black.opacity(0.5), radius: r * 0.008, x: r * 0.006, y: r * 0.012)
            .rotationEffect(.degrees(degrees(peakRPM)))
            .animation(.easeOut(duration: 0.25), value: peakRPM)
    }

    /// Straight black needle with an off-white pointer, reaching into the ticks.
    private func needle(_ r: CGFloat) -> some View {
        NeedleShape(tail: 0, root: 0.018, tip: 0.0145, length: 0.745)
            .fill(LinearGradient(
                stops: [
                    .init(color: Color(white: 0.05), location: 0),
                    .init(color: Color(white: 0.05), location: 0.727),
                    .init(color: Vintage.dialWhite, location: 0.727),
                    .init(color: Vintage.dialWhite, location: 1),
                ],
                startPoint: .leading, endPoint: .trailing
            ))
            .frame(width: 2 * r, height: 2 * r)
            .shadow(color: .black.opacity(0.65), radius: r * 0.01, x: r * 0.008, y: r * 0.016)
            .rotationEffect(.degrees(needleDegrees))
            .animation(needleAnimation, value: needleDegrees)
    }

    /// Black boss under a polished chrome dome.
    private func hub(_ r: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(white: 0.17), Color(white: 0.03)],
                    center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: r * 0.17
                ))
                .frame(width: r * 0.32, height: r * 0.32)
                .shadow(color: .black.opacity(0.55), radius: r * 0.018, x: r * 0.01, y: r * 0.018)
            Circle()
                .fill(RadialGradient(
                    stops: [
                        .init(color: Vintage.chrome(0.78), location: 0.00),
                        .init(color: Vintage.chrome(0.55), location: 0.40),
                        .init(color: Vintage.chrome(0.28), location: 0.82),
                        .init(color: Vintage.chrome(0.45), location: 1.00),
                    ],
                    center: UnitPoint(x: 0.4, y: 0.36), startRadius: 0, endRadius: r * 0.15
                ))
                .overlay(
                    // Soft window reflection low on the dome.
                    Ellipse()
                        .fill(RadialGradient(colors: [.white.opacity(0.6), .white.opacity(0)], center: .center, startRadius: 0, endRadius: r * 0.075))
                        .frame(width: r * 0.17, height: r * 0.09)
                        .rotationEffect(.degrees(-35))
                        .offset(x: r * 0.03, y: r * 0.045)
                )
                .overlay(Circle().strokeBorder(Vintage.chrome(0.95).opacity(0.8), lineWidth: max(1, r * 0.006)))
                .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: max(1, r * 0.004)))
                .frame(width: r * 0.27, height: r * 0.27)
        }
    }

    /// Faint reflection on the glass.
    private func glass(_ r: CGFloat) -> some View {
        Circle()
            .fill(LinearGradient(
                colors: [.white.opacity(0.08), .white.opacity(0.02), .clear],
                startPoint: .topLeading, endPoint: .center
            ))
            .frame(width: 2 * r * Dial.faceRadius, height: 2 * r * Dial.faceRadius)
            .allowsHitTesting(false)
    }
}

/// Static instrument: bezel, face, ticks, numerals, stop pin, centre disc and printing.
private struct Dial: View {
    let maxRPM: Double
    let redline: Double
    let dialName: String

    /// Radii and offsets as fractions of the gauge radius.
    static let bezelInner: CGFloat = 0.86
    static let faceRadius: CGFloat = 0.795
    static let discRadius: CGFloat = 0.415
    static let tickOuter: CGFloat = 0.765
    static let numeralRadius: CGFloat = 0.6
    static let jewelY: CGFloat = 0.6
    static let jewelSize: CGFloat = 0.11

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)

            // Chrome bezel and dished face of the Smiths original; the small gauges share
            // the plainer InstrumentCase.
            drawBezel(&context, c, r)
            drawFace(&context, c, r)
            drawScale(&context, c, r)
            drawStopPin(&context, c, r)
            drawDisc(&context, c, r)
            drawPrinting(&context, c, r)
            drawJewelLabel(&context, c, r)
        }
    }

    private func drawBezel(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let outer = circle(c, r)
        context.fill(outer, with: .conicGradient(Vintage.chromeStops, center: c, angle: .degrees(-90)))
        // Rolled profile: dark where the rim turns away at both edges, a soft bright crown.
        context.fill(outer, with: .radialGradient(
            Gradient(stops: [
                .init(color: .black.opacity(0.55), location: Self.bezelInner),
                .init(color: .clear, location: Self.bezelInner + 0.035),
                .init(color: .white.opacity(0.22), location: 0.94),
                .init(color: .clear, location: 0.975),
                .init(color: .black.opacity(0.6), location: 1),
            ]),
            center: c, startRadius: 0, endRadius: r
        ))
        context.stroke(circle(c, r * 0.997), with: .color(.black.opacity(0.6)), lineWidth: max(1, r * 0.006))

        // Black inner flange between the bezel and the dial.
        context.fill(circle(c, r * Self.bezelInner), with: .radialGradient(
            Gradient(colors: [Color(white: 0.02), Color(white: 0.09)]),
            center: c, startRadius: r * Self.faceRadius, endRadius: r * Self.bezelInner
        ))
        context.stroke(circle(c, r * (Self.bezelInner - 0.004)), with: .color(.white.opacity(0.12)), lineWidth: max(0.5, r * 0.004))
    }

    private func drawFace(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let f = Self.faceRadius
        let face = circle(c, r * f)
        // Dished face: shadowed round the raised disc, lightest across the numerals, then
        // falling away into the rim.
        context.fill(face, with: .radialGradient(
            Gradient(stops: [
                .init(color: faceTone(0.12), location: Self.discRadius / f),
                .init(color: faceTone(0.22), location: 0.64),
                .init(color: faceTone(0.27), location: 0.8),
                .init(color: faceTone(0.22), location: 0.93),
                .init(color: faceTone(0.07), location: 1),
            ]),
            center: c, startRadius: 0, endRadius: r * f
        ))
        // Light falling from the upper left.
        context.fill(face, with: .linearGradient(
            Gradient(colors: [.white.opacity(0.07), .clear, .black.opacity(0.2)]),
            startPoint: CGPoint(x: c.x - r * f, y: c.y - r * f),
            endPoint: CGPoint(x: c.x + r * f, y: c.y + r * f)
        ))
    }

    /// Warm charcoal at brightness `w`.
    private func faceTone(_ w: Double) -> Color {
        Color(red: w * 1.04, green: w, blue: w * 0.93)
    }

    private func drawScale(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let marks = stride(from: 0.0, through: maxRPM, by: 500).map { $0 }
        let labels = marks.filter { $0.truncatingRemainder(dividingBy: 1000) == 0 }.map { "\(Int($0 / 100))" }

        // Near-square tick blocks just inside the rim.
        for value in marks {
            let major = value.truncatingRemainder(dividingBy: 1000) == 0
            let length = r * (major ? 0.042 : 0.034)
            let width = r * 0.03
            var tick = context
            tick.translateBy(x: c.x, y: c.y)
            tick.rotate(by: angle(value))
            tick.fill(
                Path(roundedRect: CGRect(x: r * Self.tickOuter - length, y: -width / 2, width: length, height: width), cornerRadius: width * 0.15),
                with: .color(Vintage.dialWhite)
            )
        }

        // Upright squared numerals, shrunk on wide scales so neighbours never touch.
        let spacing = Self.numeralRadius * CGFloat(RevCounterGauge.sweep * .pi / 180) / CGFloat(max(labels.count - 1, 1))
        let widest = labels.map { SquareNumerals.width(of: $0, height: 1) }.max() ?? 1
        let height = r * min(0.135, 0.8 * spacing / widest)
        var numerals = Path()
        for (index, label) in labels.enumerated() {
            numerals.addPath(SquareNumerals.path(label, height: height, center: point(c, r * Self.numeralRadius, angle(Double(index) * 1000).radians)))
        }
        context.stroke(numerals, with: .color(Vintage.dialWhite), style: SquareNumerals.style(height: height))
    }

    /// Chrome pin the needle rests against below zero.
    private func drawStopPin(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let radius = r * 0.7
        let pin = r * 0.02
        // Sits against the side of the resting needle (half-width ≈ 0.0145 r there).
        let theta = RevCounterGauge.restAngle * .pi / 180 - Double((r * 0.0145 + pin) / radius)
        let p = point(c, radius, theta)
        let head = circle(p, pin)
        context.fill(circle(CGPoint(x: p.x + pin * 0.3, y: p.y + pin * 0.5), pin), with: .color(.black.opacity(0.5)))
        context.fill(head, with: .radialGradient(
            Gradient(colors: [Vintage.chrome(1), Vintage.chrome(0.55), Vintage.chrome(0.3)]),
            center: CGPoint(x: p.x - pin * 0.35, y: p.y - pin * 0.35), startRadius: 0, endRadius: pin * 1.4
        ))
    }

    private func drawDisc(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let disc = circle(c, r * Self.discRadius)
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.75), radius: r * 0.035))
            layer.fill(disc, with: .radialGradient(
                Gradient(colors: [Vintage.discLight, Vintage.discShade]),
                center: CGPoint(x: c.x - r * 0.1, y: c.y - r * 0.14), startRadius: 0, endRadius: r * 0.55
            ))
        }
        context.stroke(disc, with: .color(.black.opacity(0.3)), lineWidth: max(1, r * 0.005))

        // Ladder-hatched danger sector from the redline to the end of the scale.
        if redline < maxRPM {
            let inner = r * 0.175
            let outer = r * 0.335
            let from = angle(redline)
            let to = angle(maxRPM)
            var sector = Path()
            sector.addArc(center: c, radius: outer, startAngle: from, endAngle: to, clockwise: false)
            sector.addArc(center: c, radius: inner, startAngle: to, endAngle: from, clockwise: true)
            sector.closeSubpath()

            let rungs = 10
            var ladder = Path()
            for step in 1..<rungs {
                let radius = inner + (outer - inner) * CGFloat(step) / CGFloat(rungs)
                ladder.move(to: point(c, radius, from.radians))
                ladder.addArc(center: c, radius: radius, startAngle: from, endAngle: to, clockwise: false)
            }
            let ink = Color(white: 0.12)
            // Round joins: the move lands a hair off the arc start, and a miter there spikes.
            context.stroke(ladder, with: .color(ink), style: StrokeStyle(lineWidth: max(0.6, r * 0.0055), lineJoin: .round))
            context.stroke(sector, with: .color(ink), style: StrokeStyle(lineWidth: max(0.8, r * 0.007), lineJoin: .round))
        }

        // Two slotted screws holding the disc.
        for theta in [-10.0, 170.0] {
            let p = point(c, r * 0.205, theta * .pi / 180)
            let head = r * 0.017
            context.fill(circle(p, head), with: .radialGradient(
                Gradient(colors: [Vintage.chrome(0.95), Vintage.chrome(0.5)]),
                center: CGPoint(x: p.x - head * 0.3, y: p.y - head * 0.3), startRadius: 0, endRadius: head * 1.3
            ))
            context.stroke(circle(p, head), with: .color(.black.opacity(0.35)), lineWidth: max(0.5, r * 0.003))
            var slot = Path()
            let slant = (theta + 60) * .pi / 180
            slot.move(to: point(p, head * 0.85, slant))
            slot.addLine(to: point(p, head * 0.85, slant + .pi))
            context.stroke(slot, with: .color(.black.opacity(0.6)), lineWidth: max(0.5, r * 0.004))
        }
    }

    private func drawPrinting(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let ink = Color(white: 0.1)

        // The maker's name under the top of the disc, in condensed serif capitals.
        let name = dialName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            let lettering = context.resolve(
                Text(verbatim: name)
                    .font(Vintage.makerFont(r * 0.064))
                    .tracking(r * 0.004)
                    .foregroundStyle(ink)
            )
            let natural = lettering.measure(in: CGSize(width: CGFloat.infinity, height: r)).width * Vintage.makerCondensing
            // Long names shrink to stay inside the disc.
            let fit = min(1, r * 0.24 / max(natural, 1))
            var maker = context
            maker.translateBy(x: c.x, y: c.y - r * (0.355 + 0.02 * (1 - fit)))
            maker.scaleBy(x: Vintage.makerCondensing * fit, y: fit)
            maker.draw(lettering, at: .zero)
        }

        context.draw(
            Text(verbatim: "RPM")
                .font(Vintage.dialFont(r * 0.106))
                .tracking(r * 0.014)
                .foregroundStyle(ink),
            at: CGPoint(x: c.x + r * 0.007, y: c.y + r * 0.296)
        )
        context.draw(
            Text(verbatim: "X100")
                .font(Vintage.dialFont(r * 0.058, light: true))
                .tracking(r * 0.004)
                .foregroundStyle(ink),
            at: CGPoint(x: c.x, y: c.y + r * 0.37)
        )
    }

    /// "SHIFT" printed in an arc over the warning jewel.
    private func drawJewelLabel(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let center = CGPoint(x: c.x, y: c.y + r * Self.jewelY)
        let radius = r * 0.08
        let tracking = r * 0.006
        let letters = "SHIFT".map {
            context.resolve(Text(String($0)).font(Vintage.dialFont(r * 0.042)).foregroundStyle(Vintage.dialWhite.opacity(0.95)))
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
        InstrumentCase.circle(c, radius)
    }

    private func point(_ c: CGPoint, _ radius: CGFloat, _ radians: Double) -> CGPoint {
        CGPoint(x: c.x + radius * cos(radians), y: c.y + radius * sin(radians))
    }
}

/// The squared numerals painted on 1950s Smiths dials: straight strokes, rounded outer
/// corners and square ends. No system font has them, so they are drawn as stroke paths.
private enum SquareNumerals {
    /// Proportions as fractions of the numeral height.
    static let stroke: CGFloat = 0.19
    static let glyphWidth: CGFloat = 0.62
    static let gap: CGFloat = 0.1

    private struct Line {
        var points: [CGPoint]
        var closed = false
    }

    static func style(height: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: stroke * height, lineCap: .butt, lineJoin: .round)
    }

    static func width(of text: String, height: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return (text.reduce(0) { $0 + advance($1) } + gap * CGFloat(text.count - 1)) * height
    }

    /// Centre lines of the strokes for `text` centred on `center`; stroke with `style(height:)`.
    static func path(_ text: String, height h: CGFloat, center: CGPoint) -> Path {
        var path = Path()
        var x = center.x - width(of: text, height: h) / 2
        let y = center.y - h / 2
        for character in text {
            for line in glyph(character) {
                guard let first = line.points.first else { continue }
                path.move(to: CGPoint(x: x + first.x * h, y: y + first.y * h))
                for p in line.points.dropFirst() {
                    path.addLine(to: CGPoint(x: x + p.x * h, y: y + p.y * h))
                }
                if line.closed { path.closeSubpath() }
            }
            x += (advance(character) + gap) * h
        }
        return path
    }

    private static func advance(_ character: Character) -> CGFloat {
        character == "1" ? stroke : glyphWidth
    }

    /// Strokes in a box `glyphWidth` wide and 1 high. Open ends that should meet the box
    /// edge run to it, since the caps are square.
    private static func glyph(_ character: Character) -> [Line] {
        let w = glyphWidth
        let l = stroke / 2, r = w - stroke / 2
        let t = stroke / 2, b = 1 - stroke / 2, m: CGFloat = 0.5
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        switch character {
        case "0": return [Line(points: [p(l, t), p(r, t), p(r, b), p(l, b)], closed: true)]
        case "1": return [Line(points: [p(l, 0), p(l, 1)])]
        case "2": return [Line(points: [p(l, 0.3), p(l, t), p(r, t), p(r, 0.42), p(l, 0.64), p(l, b), p(w, b)])]
        case "3": return [
            Line(points: [p(0, t), p(r, t), p(r, b), p(0, b)]),
            Line(points: [p(0.2, m), p(r, m)]),
        ]
        case "4": return [
            Line(points: [p(l, 0), p(l, 0.66), p(w, 0.66)]),
            Line(points: [p(0.425, 0.3), p(0.425, 1)]),
        ]
        case "5": return [Line(points: [p(w, t), p(l, t), p(l, m), p(r, m), p(r, b), p(l, b), p(l, 0.7)])]
        case "6": return [Line(points: [p(w, t), p(l, t), p(l, b), p(r, b), p(r, m), p(l, m)])]
        case "7": return [Line(points: [p(l, 0.3), p(l, t), p(r, t), p(r, 1)])]
        case "8": return [
            Line(points: [p(l, t), p(r, t), p(r, b), p(l, b)], closed: true),
            Line(points: [p(l, m), p(r, m)]),
        ]
        case "9": return [Line(points: [p(r, m), p(l, m), p(l, t), p(r, t), p(r, b), p(0, b)])]
        default: return []
        }
    }
}

/// Needle pointing right (0°) from the centre of its frame. Lengths are fractions of the
/// frame radius.
nonisolated struct NeedleShape: Shape {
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
    RevCounterGauge(rpm: 3250, maxRPM: 6000, redline: 5500, peakRPM: 4400, isLive: true)
        .padding()
        .background(Color.black)
}

#Preview("Over redline") {
    RevCounterGauge(rpm: 5600, maxRPM: 6000, redline: 5500, peakRPM: 5700, isLive: true)
        .padding()
        .background(Color.black)
}

#Preview("8000 scale, no data") {
    RevCounterGauge(rpm: 0, maxRPM: 8000, redline: 5500, peakRPM: 0, isLive: false)
        .padding()
        .background(Color.black)
}

#Preview("12000 scale, long name") {
    RevCounterGauge(rpm: 7400, maxRPM: 12000, redline: 9500, peakRPM: 8200, isLive: true, dialName: "VINTAGE MOTOR WORKS")
        .padding()
        .background(Color.black)
}
