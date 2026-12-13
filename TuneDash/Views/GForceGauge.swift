import SwiftUI
import TuneDashCore

/// The car's g-forces as a ball on a friction circle, like the g-meters of modern sports
/// cars, drawn as a period instrument in the dashboard's look: rings at 0.5 and 1 g,
/// cross hairs ticked every 0.1 g, and the strongest g-force each way printed at the end
/// of its axis and marked on it with a red tell-tale. Speeding up is up, braking down,
/// and a right-hand bend moves the ball right, as in the replay's friction circle.
///
/// A lamp shows the state: green while live, blinking amber while the motion sensors
/// learn which way the car's forward is (that takes a little driving), dark when off.
struct GForceGauge: View {
    /// Nil without a reading.
    var reading: GReading?
    var peaks: GForcePeaks
    var status: MotionTracker.Status

    @Environment(\.dashLook) private var look

    /// G at the outer ring, and as far as the ball goes.
    static let fullScale = 1.0
    static let maxG = 1.15
    /// Fractions of the gauge radius.
    static let plotRadius: CGFloat = 0.47
    static let ballSize: CGFloat = 0.13
    static let figureRadius: CGFloat = 0.735

    static func faceRadius(_ look: DashLook) -> CGFloat {
        look == .german ? German.faceRadius : 0.87
    }

    /// Where a g-force goes, as fractions of the radius from the centre: right and up are
    /// positive on screen, so y is flipped. Anything past `maxG` sits on that circle.
    static func offset(lateral: Double, longitudinal: Double) -> CGPoint {
        var x = lateral, y = longitudinal
        let length = (x * x + y * y).squareRoot()
        if length > maxG {
            x *= maxG / length
            y *= maxG / length
        }
        let k = Double(plotRadius) / fullScale
        return CGPoint(x: x * k, y: -y * k)
    }

    private var isLive: Bool { status == .live && reading != nil }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let r = size / 2
            ZStack {
                GForceDial(look: look, notice: notice)
                PeakFigures(look: look, peaks: status == .off || status == .unavailable ? nil : peaks, faded: !isLive)
                if !peaks.isEmpty { telltales(r) }
                lamp(r)
                if let reading, status == .live {
                    ball(r)
                        .offset(x: r * Self.offset(lateral: reading.lateral, longitudinal: reading.longitudinal).x,
                                y: r * Self.offset(lateral: reading.lateral, longitudinal: reading.longitudinal).y)
                        .animation(.linear(duration: 1 / MotionTracker.displayRate), value: reading)
                        .transition(.opacity)
                }
                glass(r)
            }
            .animation(.easeInOut(duration: 0.3), value: isLive)
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("G-force")
        .accessibilityValue(accessibilityValue)
    }

    /// Printed in the middle while there's no ball to show.
    private var notice: [String] {
        switch status {
        case .off: []
        case .unavailable: ["NO MOTION", "SENSORS"]
        case .learning: ["DRIVE TO", "CALIBRATE"]
        case .live: []
        }
    }

    /// A white ball, lit from the top left, with its shadow on the face.
    private func ball(_ r: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(
                colors: [.white, look.needle, look.needle.opacity(0.75), Color(white: 0.35)],
                center: UnitPoint(x: 0.36, y: 0.32), startRadius: 0, endRadius: r * Self.ballSize * 0.62
            ))
            .frame(width: r * Self.ballSize, height: r * Self.ballSize)
            .shadow(color: .black.opacity(0.7), radius: r * 0.015, x: r * 0.01, y: r * 0.02)
    }

    /// A short red bar across each axis where its peak was.
    private func telltales(_ r: CGFloat) -> some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let length = r * 0.085, width = max(1.2, r * 0.022)
            let marks: [(Double, Double)] = [
                (peaks.right, 0), (-peaks.left, 0), (0, peaks.accelerating), (0, -peaks.braking),
            ]
            var path = Path()
            for (lateral, longitudinal) in marks where max(abs(lateral), abs(longitudinal)) >= 0.02 {
                let p = Self.offset(lateral: lateral, longitudinal: longitudinal)
                let at = CGPoint(x: c.x + r * p.x, y: c.y + r * p.y)
                if lateral != 0 {
                    path.move(to: CGPoint(x: at.x, y: at.y - length / 2))
                    path.addLine(to: CGPoint(x: at.x, y: at.y + length / 2))
                } else {
                    path.move(to: CGPoint(x: at.x - length / 2, y: at.y))
                    path.addLine(to: CGPoint(x: at.x + length / 2, y: at.y))
                }
            }
            context.stroke(path, with: .color(look.warning.opacity(isLive ? 0.95 : 0.35)), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        .shadow(color: .black.opacity(0.5), radius: r * 0.006, x: r * 0.004, y: r * 0.008)
        .animation(.easeOut(duration: 0.25), value: peaks)
        .allowsHitTesting(false)
    }

    /// Green while live, blinking amber while learning, dark otherwise.
    private func lamp(_ r: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 0.6)) { timeline in
            let blink = Int(timeline.date.timeIntervalSinceReferenceDate / 0.6) % 2 == 0
            let color = status == .learning ? Vintage.amber : Vintage.lamp
            let lit = status == .live || (status == .learning && blink)
            Group {
                switch look {
                case .german:
                    German.Lamp(color: color, lit: lit, r: r, x: 0.5, y: -0.5)
                case .british:
                    Jewel(color: color, lit: lit, rim: AnyShapeStyle(LinearGradient(
                        colors: [Color(white: 0.2), Color(white: 0.02)], startPoint: .top, endPoint: .bottom
                    )))
                    .frame(width: r * 0.11, height: r * 0.11)
                    .offset(x: r * 0.5, y: r * -0.5)
                    .animation(.easeInOut(duration: 0.12), value: lit)
                }
            }
        }
    }

    private func glass(_ r: CGFloat) -> some View {
        Circle()
            .fill(LinearGradient(
                colors: [.white.opacity(look == .german ? 0.09 : 0.1), .white.opacity(0.02), .clear],
                startPoint: .topLeading, endPoint: .center
            ))
            .frame(width: 2 * r * Self.faceRadius(look), height: 2 * r * Self.faceRadius(look))
            .allowsHitTesting(false)
    }

    private var accessibilityValue: String {
        switch status {
        case .off: return "Off"
        case .unavailable: return "This device has no motion sensors"
        case .learning: return "Learning which way is forward. Drive on for a while: speed up, brake and turn."
        case .live:
            guard let reading else { return "No reading" }
            var parts: [String] = []
            let side = reading.lateral >= 0 ? "right" : "left"
            parts.append("Cornering " + Self.figure(abs(reading.lateral)) + " g " + side)
            let along = reading.longitudinal >= 0 ? "speeding up" : "braking"
            parts.append(Self.figure(abs(reading.longitudinal)) + " g " + along)
            if !peaks.isEmpty {
                parts.append("Peaks: left \(Self.figure(peaks.left)), right \(Self.figure(peaks.right)), "
                    + "speeding up \(Self.figure(peaks.accelerating)), braking \(Self.figure(peaks.braking)) g")
            }
            return parts.joined(separator: ", ")
        }
    }

    /// `0.62`
    static func figure(_ g: Double) -> String {
        // Never "-0.00": a peak that hasn't moved is plain zero.
        String(format: "%.2f", min(max(g, 0), 9.99) + 0)
    }
}

/// The static instrument: case, face, rings, cross hairs, ticks and printing.
private struct GForceDial: View {
    let look: DashLook
    /// Lines printed in the middle, such as while the meter is learning.
    let notice: [String]

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let face = GForceGauge.faceRadius(look)
            switch look {
            case .german:
                German.drawCase(&context, c, r)
            case .british:
                InstrumentCase.drawBezel(&context, center: c, radius: r, faceRadius: face)
                look.drawSmallFace(&context, center: c, radius: r, faceRadius: face)
            }
            drawGrid(&context, c, r)
            drawPrinting(&context, c, r)
        }
    }

    private func drawGrid(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let ink = look.printing
        let plot = r * GForceGauge.plotRadius
        // The 1 g ring solid, 0.5 g thinner.
        context.stroke(InstrumentCase.circle(c, plot), with: .color(ink), lineWidth: max(0.8, r * 0.018))
        context.stroke(InstrumentCase.circle(c, plot * 0.5), with: .color(ink.opacity(0.85)), lineWidth: max(0.6, r * 0.01))

        // Cross hairs to the 1 g ring, ticked every 0.1 g, longer at 0.5.
        var hairs = Path()
        hairs.move(to: CGPoint(x: c.x - plot, y: c.y))
        hairs.addLine(to: CGPoint(x: c.x + plot, y: c.y))
        hairs.move(to: CGPoint(x: c.x, y: c.y - plot))
        hairs.addLine(to: CGPoint(x: c.x, y: c.y + plot))
        context.stroke(hairs, with: .color(ink.opacity(0.85)), lineWidth: max(0.6, r * 0.01))

        var ticks = Path()
        for step in 1...9 where step != 5 {
            let d = plot * CGFloat(step) / 10
            let half = r * 0.022
            for sign in [-1.0, 1.0] {
                let s = CGFloat(sign)
                ticks.move(to: CGPoint(x: c.x + s * d, y: c.y - half))
                ticks.addLine(to: CGPoint(x: c.x + s * d, y: c.y + half))
                ticks.move(to: CGPoint(x: c.x - half, y: c.y + s * d))
                ticks.addLine(to: CGPoint(x: c.x + half, y: c.y + s * d))
            }
        }
        context.stroke(ticks, with: .color(ink.opacity(0.9)), lineWidth: max(0.5, r * 0.01))

        // A short tick on each axis just outside the 1 g ring, as on a scale.
        var outer = Path()
        for angle in stride(from: 0.0, to: 360, by: 90) {
            let a = angle * .pi / 180
            outer.move(to: CGPoint(x: c.x + plot * cos(a), y: c.y + plot * sin(a)))
            outer.addLine(to: CGPoint(x: c.x + (plot + r * 0.045) * cos(a), y: c.y + (plot + r * 0.045) * sin(a)))
        }
        context.stroke(outer, with: .color(ink), lineWidth: max(0.8, r * 0.02))
    }

    private func drawPrinting(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        let ink = look.printing
        let plot = r * GForceGauge.plotRadius
        func print(_ text: String, size: CGFloat, at point: CGPoint, opacity: Double = 1, color: Color? = nil) {
            context.draw(
                Text(verbatim: text)
                    .font(look.figureFont(r * size))
                    .tracking(r * size * 0.08)
                    .foregroundStyle((color ?? ink).opacity(opacity)),
                at: point
            )
        }

        // The rings' values on the diagonal, bottom right, clear of the axes and the figures.
        let diagonal = CGFloat(cos(Double.pi / 4))
        print("½", size: 0.075, at: CGPoint(x: c.x + plot * 0.5 * diagonal + r * 0.045, y: c.y + plot * 0.5 * diagonal + r * 0.045), opacity: 0.85)
        print("1 G", size: 0.075, at: CGPoint(x: c.x + plot * diagonal + r * 0.075, y: c.y + plot * diagonal + r * 0.06))

        // What the axes mean, between the ring and the figures.
        let label = 0.052
        print("ACCEL", size: label, at: CGPoint(x: c.x, y: c.y - r * 0.6), opacity: 0.8)
        print("BRAKE", size: label, at: CGPoint(x: c.x, y: c.y + r * 0.6), opacity: 0.8)
        print("L", size: label, at: CGPoint(x: c.x - r * GForceGauge.figureRadius, y: c.y + r * 0.1), opacity: 0.8)
        print("R", size: label, at: CGPoint(x: c.x + r * GForceGauge.figureRadius, y: c.y + r * 0.1), opacity: 0.8)

        // While there's no ball: why, on a small plate over the cross hairs.
        guard !notice.isEmpty else { return }
        let size = 0.062, pitch = r * 0.085
        let lines = notice.map {
            context.resolve(Text(verbatim: $0).font(look.figureFont(r * size)).tracking(r * size * 0.08).foregroundStyle(Vintage.amber))
        }
        let width = lines.map { $0.measure(in: CGSize(width: r * 2, height: r)).width }.max() ?? 0
        let height = pitch * CGFloat(lines.count)
        let plate = Path(
            roundedRect: CGRect(x: c.x - width / 2 - r * 0.04, y: c.y - height / 2 - r * 0.025, width: width + r * 0.08, height: height + r * 0.05),
            cornerRadius: r * 0.03
        )
        context.fill(plate, with: .color(Color(white: 0.05)))
        context.stroke(plate, with: .color(Vintage.amber.opacity(0.5)), lineWidth: max(0.5, r * 0.006))
        for (index, line) in lines.enumerated() {
            context.draw(line, at: CGPoint(x: c.x, y: c.y + (CGFloat(index) - CGFloat(lines.count - 1) / 2) * pitch))
        }
    }
}

/// The strongest g-force each way, at the end of its axis.
private struct PeakFigures: View {
    let look: DashLook
    /// Nil prints dashes, while the sensors are off.
    let peaks: GForcePeaks?
    let faded: Bool

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let d = r * GForceGauge.figureRadius
            let figures: [(Double?, CGPoint)] = [
                (peaks?.accelerating, CGPoint(x: c.x, y: c.y - d)),
                (peaks?.braking, CGPoint(x: c.x, y: c.y + d)),
                (peaks?.left, CGPoint(x: c.x - d, y: c.y - r * 0.01)),
                (peaks?.right, CGPoint(x: c.x + d, y: c.y - r * 0.01)),
            ]
            for (value, point) in figures {
                context.draw(
                    Text(verbatim: value.map(GForceGauge.figure) ?? "—")
                        .font(look.figureFont(r * 0.11))
                        .monospacedDigit()
                        .foregroundStyle(look.needle.opacity(faded ? 0.45 : 0.92)),
                    at: point
                )
            }
        }
        .allowsHitTesting(false)
    }
}

#Preview("German, live") {
    HStack(spacing: 12) {
        GForceGauge(reading: GReading(lateral: 0.42, longitudinal: -0.25), peaks: {
            var p = GForcePeaks()
            p.record(GReading(lateral: 0.61, longitudinal: 0.28))
            p.record(GReading(lateral: -0.48, longitudinal: -0.72))
            return p
        }(), status: .live)
        GForceGauge(reading: nil, peaks: GForcePeaks(), status: .learning)
    }
    .environment(\.dashLook, .german)
    .padding()
    .background(Color.black)
}

#Preview("German, sizes") {
    HStack(spacing: 12) {
        GForceGauge(reading: GReading(lateral: -0.2, longitudinal: 0.15), peaks: GForcePeaks(), status: .live)
            .frame(width: 110)
        GForceGauge(reading: nil, peaks: GForcePeaks(), status: .off)
            .frame(width: 110)
        GForceGauge(reading: nil, peaks: GForcePeaks(), status: .unavailable)
            .frame(width: 110)
    }
    .environment(\.dashLook, .german)
    .padding()
    .background(Color.black)
}

#Preview("British") {
    HStack(spacing: 12) {
        GForceGauge(reading: GReading(lateral: 0.9, longitudinal: 0.8), peaks: {
            var p = GForcePeaks()
            p.record(GReading(lateral: 0.9, longitudinal: 0.8))
            p.record(GReading(lateral: -0.3, longitudinal: -0.5))
            return p
        }(), status: .live)
        GForceGauge(reading: nil, peaks: GForcePeaks(), status: .learning)
    }
    .environment(\.dashLook, .british)
    .padding()
    .background(Color.black)
}
