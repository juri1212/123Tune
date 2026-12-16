import SwiftUI

/// A period sports steering wheel seen from the driver's seat: a varnished wood rim with a
/// black inlay, three slotted black spokes and a horn push in a chrome ring. It turns by
/// `angle`; the sheen on the varnish stays put, since the light doesn't turn with it.
struct SteeringWheel: View {
    /// Degrees, positive clockwise (steering right).
    var angle: Double

    /// Fractions of the wheel's radius.
    nonisolated static let rimWidth: CGFloat = 0.085
    nonisolated static let hubRadius: CGFloat = 0.2

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            ZStack {
                WheelBody()
                    .rotationEffect(.degrees(angle))
                    .animation(.interpolatingSpring(stiffness: 30, damping: 10), value: angle)
                Sheen()
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// Steering wheel angle for a car turning at `turnRate` degrees per second at `speed`
    /// m/s, from the bicycle model: the front wheels steer `atan(wheelbase × yaw rate /
    /// speed)`, and the steering box multiplies that by its ratio. Nil inputs mean straight
    /// ahead.
    static func angle(turnRate: Double?, speed: Double?) -> Double {
        guard let turnRate, let speed, speed > 1 else { return 0 }
        let yaw = turnRate * .pi / 180
        let roadWheels = atan(wheelbase * yaw / speed) * 180 / .pi
        return min(max(roadWheels * steeringRatio, -lockAngle), lockAngle)
    }

    /// A roadster of the period: about 2.3 m between the axles and three turns lock to lock.
    static let wheelbase = 2.3
    static let steeringRatio = 15.0
    static let lockAngle = 540.0
}

/// Everything that turns: rim, spokes and hub.
private struct WheelBody: View {
    /// Spoke directions at straight ahead, degrees clockwise from pointing right.
    static let spokes: [Double] = [165, 15, 90]

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            drawSpokes(&context, c, r)
            drawRim(&context, c, r)
            drawHub(&context, c, r)
        }
    }

    private func drawRim(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let width = r * SteeringWheel.rimWidth
        let middle = r - width / 2
        var rim = Path()
        rim.addArc(center: c, radius: middle, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
        let style = StrokeStyle(lineWidth: width)

        // Shadow on the dash behind.
        var shadow = context
        shadow.addFilter(.shadow(color: .black.opacity(0.7), radius: r * 0.03, x: r * 0.01, y: r * 0.025))
        shadow.stroke(rim, with: .color(Wood.dark), style: style)

        // Varnished wood, the grain running round the rim in bands of light and dark.
        context.stroke(rim, with: .conicGradient(Wood.grain, center: c), style: style)
        context.stroke(rim, with: .radialGradient(
            Gradient(stops: [
                .init(color: .black.opacity(0.45), location: (r - width) / r),
                .init(color: .clear, location: (r - width * 0.62) / r),
                .init(color: .clear, location: (r - width * 0.38) / r),
                .init(color: .black.opacity(0.5), location: 1),
            ]),
            center: c, startRadius: 0, endRadius: r
        ), style: style)
        // Fine grain lines.
        var random = SplitMix(seed: 0x57EE)
        for _ in 0..<26 {
            let radius = r - width * (0.12 + 0.76 * random.unit())
            let start = Double(random.unit()) * 360
            let length = 20 + Double(random.unit()) * 70
            var line = Path()
            line.addArc(center: c, radius: radius, startAngle: .degrees(start), endAngle: .degrees(start + length), clockwise: false)
            context.stroke(line, with: .color(Wood.dark.opacity(0.35 + 0.3 * Double(random.unit()))), lineWidth: max(0.5, r * 0.0025))
        }
        // The black inlay, two fine lines round the middle of the rim.
        for offset in [-0.13, 0.13] {
            var inlay = Path()
            inlay.addArc(center: c, radius: middle + width * offset, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            context.stroke(inlay, with: .color(Color(white: 0.04).opacity(0.9)), lineWidth: max(0.6, r * 0.004))
        }
    }

    private func drawSpokes(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        // Three spokes: two dipping a little below the horizontal and one down to six
        // o'clock, leaving the instruments clear through the top of the wheel. 0° points
        // right, angles grow clockwise.
        for direction in Self.spokes {
            var spoke = context
            spoke.translateBy(x: c.x, y: c.y)
            spoke.rotate(by: .degrees(direction))
            let length = r * (1 - SteeringWheel.rimWidth / 2)
            var shape = Path()
            shape.move(to: CGPoint(x: 0, y: -r * 0.1))
            shape.addLine(to: CGPoint(x: length, y: -r * 0.055))
            shape.addLine(to: CGPoint(x: length, y: r * 0.055))
            shape.addLine(to: CGPoint(x: 0, y: r * 0.1))
            shape.closeSubpath()
            var shadow = spoke
            shadow.addFilter(.shadow(color: .black.opacity(0.6), radius: r * 0.02, x: 0, y: r * 0.02))
            shadow.fill(shape, with: .linearGradient(
                Gradient(colors: [Color(white: 0.2), Color(white: 0.07), Color(white: 0.12)]),
                startPoint: CGPoint(x: 0, y: -r * 0.1), endPoint: CGPoint(x: 0, y: r * 0.1)
            ))
            // Lightening slot down the middle.
            let slot = Path(roundedRect: CGRect(x: r * 0.34, y: -r * 0.016, width: r * 0.42, height: r * 0.032), cornerRadius: r * 0.016)
            spoke.fill(slot, with: .color(Color(white: 0.01)))
            spoke.stroke(slot, with: .color(.white.opacity(0.12)), lineWidth: max(0.5, r * 0.003))
            // Satin edge catching the light.
            var edge = Path()
            edge.move(to: CGPoint(x: r * 0.22, y: -r * 0.089))
            edge.addLine(to: CGPoint(x: length, y: -r * 0.055))
            spoke.stroke(edge, with: .color(.white.opacity(0.18)), lineWidth: max(0.5, r * 0.004))
        }
    }

    private func drawHub(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let hub = r * SteeringWheel.hubRadius
        var boss = context
        boss.addFilter(.shadow(color: .black.opacity(0.6), radius: r * 0.02, y: r * 0.015))
        boss.fill(InstrumentCase.circle(c, hub), with: .radialGradient(
            Gradient(colors: [Color(white: 0.2), Color(white: 0.05)]),
            center: CGPoint(x: c.x - hub * 0.3, y: c.y - hub * 0.4), startRadius: 0, endRadius: hub
        ))
        // Six bolts round the boss.
        for index in 0..<6 {
            let theta = Double(index) * .pi / 3 + .pi / 6
            let p = CGPoint(x: c.x + hub * 0.8 * cos(theta), y: c.y + hub * 0.8 * sin(theta))
            context.fill(InstrumentCase.circle(p, r * 0.016), with: .color(Color(white: 0.28)))
        }
        // Chrome ring round a black horn push.
        context.fill(InstrumentCase.circle(c, hub * 0.6), with: .conicGradient(Vintage.chromeStops, center: c, angle: .degrees(-90)))
        context.fill(InstrumentCase.circle(c, hub * 0.48), with: .radialGradient(
            Gradient(colors: [Color(white: 0.22), Color(white: 0.02)]),
            center: CGPoint(x: c.x - hub * 0.15, y: c.y - hub * 0.2), startRadius: 0, endRadius: hub * 0.5
        ))
        context.stroke(InstrumentCase.circle(c, hub * 0.3), with: .color(Vintage.ivory.opacity(0.35)), lineWidth: max(0.5, r * 0.004))
    }
}

/// Window light on the varnish of the upper rim, fixed while the wheel turns.
private struct Sheen: View {
    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let width = r * SteeringWheel.rimWidth
            var highlight = Path()
            highlight.addArc(center: c, radius: r - width * 0.4, startAngle: .degrees(-150), endAngle: .degrees(-30), clockwise: false)
            context.stroke(highlight, with: .linearGradient(
                Gradient(stops: [
                    .init(color: .white.opacity(0), location: 0),
                    .init(color: .white.opacity(0.5), location: 0.35),
                    .init(color: .white.opacity(0.62), location: 0.5),
                    .init(color: .white.opacity(0.5), location: 0.65),
                    .init(color: .white.opacity(0), location: 1),
                ]),
                startPoint: CGPoint(x: c.x - r, y: c.y), endPoint: CGPoint(x: c.x + r, y: c.y)
            ), style: StrokeStyle(lineWidth: width * 0.16, lineCap: .round))
        }
        .allowsHitTesting(false)
    }
}

private enum Wood {
    static let dark = Color(red: 0.24, green: 0.1, blue: 0.035)
    static let mid = Color(red: 0.56, green: 0.27, blue: 0.1)
    static let light = Color(red: 0.74, green: 0.42, blue: 0.18)

    static let grain = Gradient(stops: [
        .init(color: mid, location: 0.00),
        .init(color: light, location: 0.07),
        .init(color: mid, location: 0.15),
        .init(color: dark, location: 0.21),
        .init(color: mid, location: 0.3),
        .init(color: light, location: 0.4),
        .init(color: mid, location: 0.47),
        .init(color: light, location: 0.58),
        .init(color: dark, location: 0.66),
        .init(color: mid, location: 0.74),
        .init(color: light, location: 0.84),
        .init(color: mid, location: 0.92),
        .init(color: mid, location: 1.00),
    ])
}

#Preview("Straight and turning") {
    VStack {
        SteeringWheel(angle: 0)
        SteeringWheel(angle: 75)
    }
    .padding()
    .background(Color(white: 0.06))
}
