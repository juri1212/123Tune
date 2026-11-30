import SwiftUI

/// Analog rev counter with a 270° dial, a red zone from the redline, a sprung
/// needle, a peak-hold marker and a digital readout.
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
            ZStack {
                Dial(maxRPM: maxRPM, redline: redline)
                sweepArc(size)
                shiftGlow(size)
                caption(size)
                if peakRPM > 0 { peakMarker(size) }
                needle(size)
                readout(size)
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

    /// Lit arc along the rim from 0 to the current rpm.
    private func sweepArc(_ size: CGFloat) -> some View {
        let red = fraction(redline) * 0.75
        return Circle()
            .trim(from: 0, to: 0.75 * fraction(shownRPM))
            .stroke(
                AngularGradient(
                    // The arc covers 0...0.75 of the circle. Past that, fade back to the
                    // start color so the round start cap (which wraps to ~1.0) isn't red.
                    stops: [
                        .init(color: .orange.opacity(0.25), location: 0),
                        .init(color: .orange, location: max(0.01, red - 0.02)),
                        .init(color: .red, location: red),
                        .init(color: .red, location: 0.8),
                        .init(color: .orange.opacity(0.25), location: 0.9),
                    ],
                    center: .center
                ),
                style: StrokeStyle(lineWidth: size * 0.024, lineCap: .round)
            )
            .frame(width: size * Dial.rimRadius, height: size * Dial.rimRadius)
            .rotationEffect(.degrees(Self.startAngle))
            .shadow(color: (overRedline ? Color.red : Color.orange).opacity(0.6), radius: size * 0.02)
            .animation(needleAnimation, value: shownRPM)
    }

    private func shiftGlow(_ size: CGFloat) -> some View {
        Circle()
            .stroke(Color.red, lineWidth: size * 0.012)
            .blur(radius: size * 0.015)
            .opacity(overRedline ? 0.9 : 0)
            .animation(.easeInOut(duration: 0.12), value: overRedline)
    }

    private func caption(_ size: CGFloat) -> some View {
        Text(overRedline ? "SHIFT" : "×1000 r/min")
            .font(.system(size: size * (overRedline ? 0.05 : 0.034), weight: overRedline ? .heavy : .medium, design: .rounded))
            .kerning(overRedline ? 3 : 0)
            .foregroundStyle(overRedline ? Color.red : Color.white.opacity(0.45))
            .offset(y: -size * 0.17)
    }

    private func peakMarker(_ size: CGFloat) -> some View {
        Triangle()
            .fill(Color.yellow)
            .frame(width: size * 0.034, height: size * 0.03)
            .rotationEffect(.degrees(-90)) // apex toward the hub
            .offset(x: size / 2 * Dial.rimRadius)
            .rotationEffect(angle(peakRPM))
            .animation(.easeOut(duration: 0.25), value: peakRPM)
    }

    private func needle(_ size: CGFloat) -> some View {
        ZStack {
            NeedleShape()
                .fill(LinearGradient(colors: [Color(white: 0.75), .orange, .orange], startPoint: .leading, endPoint: .trailing))
                .shadow(color: .orange.opacity(0.5), radius: size * 0.012)
                .rotationEffect(angle(shownRPM))
                .animation(needleAnimation, value: shownRPM)
            Circle()
                .fill(RadialGradient(colors: [Color(white: 0.32), Color(white: 0.12)], center: .topLeading, startRadius: 0, endRadius: size * 0.08))
                .frame(width: size * 0.1, height: size * 0.1)
                .overlay(Circle().stroke(Color.white.opacity(0.15), lineWidth: 1))
            Circle()
                .fill(Color.orange)
                .frame(width: size * 0.022, height: size * 0.022)
        }
    }

    private func readout(_ size: CGFloat) -> some View {
        VStack(spacing: size * 0.004) {
            Text(isLive ? Int(rpm).formatted(.number.grouping(.never)) : "––––")
                .font(.system(size: size * 0.12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(overRedline ? Color.red : Color.white)
            Text("RPM")
                .font(.system(size: size * 0.034, weight: .bold, design: .rounded))
                .kerning(2)
                .foregroundStyle(Color.white.opacity(0.45))
        }
        .offset(y: size * 0.27)
    }
}

/// Static dial face: ticks, numerals and the red zone.
private struct Dial: View {
    let maxRPM: Double
    let redline: Double

    /// Rim (sweep arc and red zone) radius as a fraction of the gauge size.
    static let rimRadius: CGFloat = 0.94

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)

            let face = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            context.fill(face, with: .radialGradient(
                Gradient(colors: [Color(white: 0.14), Color(white: 0.04)]),
                center: c, startRadius: 0, endRadius: r
            ))
            context.stroke(face, with: .linearGradient(
                Gradient(colors: [.white.opacity(0.25), .white.opacity(0.03)]),
                startPoint: CGPoint(x: c.x, y: c.y - r), endPoint: CGPoint(x: c.x, y: c.y + r)
            ), lineWidth: max(1, r * 0.012))

            // Rim track, red zone on top.
            let rim = r * Self.rimRadius
            let rimWidth = r * 0.048
            context.stroke(arc(c, rim, from: 0, to: maxRPM), with: .color(.white.opacity(0.07)),
                           style: StrokeStyle(lineWidth: rimWidth, lineCap: .round))
            if redline < maxRPM {
                context.stroke(arc(c, rim, from: redline, to: maxRPM), with: .color(.red.opacity(0.45)),
                               style: StrokeStyle(lineWidth: rimWidth, lineCap: .butt))
            }

            for value in stride(from: 0.0, through: maxRPM, by: 250) {
                let major = value.truncatingRemainder(dividingBy: 1000) == 0
                let half = !major && value.truncatingRemainder(dividingBy: 500) == 0
                let inRed = value >= redline
                let outer = r * 0.87
                let length = r * (major ? 0.12 : half ? 0.08 : 0.045)
                let a = angle(value).radians

                var tick = Path()
                tick.move(to: point(c, outer, a))
                tick.addLine(to: point(c, outer - length, a))
                let color: Color = inRed ? .red : .white.opacity(major ? 0.95 : half ? 0.7 : 0.45)
                context.stroke(tick, with: .color(color), style: StrokeStyle(
                    lineWidth: r * (major ? 0.02 : half ? 0.012 : 0.008), lineCap: .round
                ))

                if major {
                    let numeral = Text("\(Int(value / 1000))")
                        .font(.system(size: r * 0.15, weight: .semibold, design: .rounded))
                        .foregroundStyle(inRed ? Color.red : Color.white)
                    context.draw(numeral, at: point(c, r * 0.6, a))
                }
            }
        }
    }

    private func angle(_ value: Double) -> Angle {
        .degrees(RevCounterGauge.startAngle + RevCounterGauge.sweep * min(max(value / maxRPM, 0), 1))
    }

    private func point(_ c: CGPoint, _ radius: CGFloat, _ radians: Double) -> CGPoint {
        CGPoint(x: c.x + radius * cos(radians), y: c.y + radius * sin(radians))
    }

    private func arc(_ c: CGPoint, _ radius: CGFloat, from: Double, to: Double) -> Path {
        var path = Path()
        // SwiftUI's y axis points down, so clockwise: false sweeps clockwise on screen.
        path.addArc(center: c, radius: radius, startAngle: angle(from), endAngle: angle(to), clockwise: false)
        return path
    }
}

/// Tapered needle pointing right (0°) from the center of its frame.
private nonisolated struct NeedleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        var path = Path()
        path.move(to: CGPoint(x: c.x - r * 0.16, y: c.y - r * 0.028))
        path.addLine(to: CGPoint(x: c.x + r * 0.84, y: c.y - r * 0.007))
        path.addQuadCurve(to: CGPoint(x: c.x + r * 0.84, y: c.y + r * 0.007), control: CGPoint(x: c.x + r * 0.855, y: c.y))
        path.addLine(to: CGPoint(x: c.x - r * 0.16, y: c.y + r * 0.028))
        path.closeSubpath()
        return path
    }
}

private nonisolated struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview("Cruising") {
    RevCounterGauge(rpm: 3250, maxRPM: 8000, redline: 5500, peakRPM: 4400, isLive: true)
        .padding()
        .background(Color.black)
}

#Preview("Over redline") {
    RevCounterGauge(rpm: 5900, maxRPM: 8000, redline: 5500, peakRPM: 6050, isLive: true)
        .padding()
        .background(Color.black)
}
