import SwiftUI
import TuneDashCore

/// The car's g-forces as a ball on a friction circle, like the g-meters of modern sports
/// cars, drawn as a period instrument in the dashboard's look: rings every 0.25 g, cross
/// hairs ticked every 0.05 g, and the strongest g-force each way printed at the end of
/// its axis and marked on it with a red tell-tale. Three small windows show the g-forces
/// in figures: the total, sideways (LAT) and along the car (LONG), with arrows for the
/// direction. Speeding up is up, braking down, and a right-hand bend moves the ball right,
/// as in the replay's friction circle.
///
/// A lamp shows the state: green while live, blinking amber while the motion sensors
/// learn which way the car's forward is (that takes a little driving), dark when off.
struct GForceGauge: View {
    /// Nil without a reading.
    var reading: GReading?
    var peaks: GForcePeaks
    var status: MotionTracker.Status

    @Environment(\.dashLook) private var look
    /// The reading in the windows, changed at most `figureInterval` apart so the
    /// hundredths can be read.
    @State private var shown: GReading?
    @State private var shownAt = Date.distantPast

    static let figureInterval: TimeInterval = 0.2

    /// G at the outer ring, and as far as the ball goes.
    static let fullScale = 1.0
    static let maxG = 1.15
    /// Fractions of the gauge radius.
    static let plotRadius: CGFloat = 0.47
    static let ballSize: CGFloat = 0.13
    static let figureRadius: CGFloat = 0.735

    /// The figure windows: centres as fractions of the radius, and their size.
    enum Window: CaseIterable {
        case total, lateral, longitudinal

        var center: CGPoint {
            switch self {
            case .total: CGPoint(x: -0.45, y: -0.55)
            case .lateral: CGPoint(x: -0.45, y: 0.55)
            case .longitudinal: CGPoint(x: 0.45, y: 0.55)
            }
        }

        var label: String {
            switch self {
            case .total: "TOTAL"
            case .lateral: "LAT"
            case .longitudinal: "LONG"
            }
        }

        static let width: CGFloat = 0.33
        static let height: CGFloat = 0.12

        func rect(_ c: CGPoint, _ r: CGFloat) -> CGRect {
            CGRect(
                x: c.x + r * (center.x - Self.width / 2), y: c.y + r * (center.y - Self.height / 2),
                width: r * Self.width, height: r * Self.height
            )
        }
    }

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
                LiveFigures(look: look, reading: isLive ? shown : nil)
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
        .onChange(of: status == .live ? reading : nil, initial: true) { _, new in
            let now = Date.now
            guard new == nil || shown == nil || now.timeIntervalSince(shownAt) >= Self.figureInterval else { return }
            shown = new
            shownAt = now
        }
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
            var parts = ["Total " + Self.figure(reading.magnitude) + " g"]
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
        // The 1 g ring solid, 0.5 g thinner, 0.25 and 0.75 g dotted.
        context.stroke(InstrumentCase.circle(c, plot), with: .color(ink), lineWidth: max(0.8, r * 0.018))
        context.stroke(InstrumentCase.circle(c, plot * 0.5), with: .color(ink.opacity(0.85)), lineWidth: max(0.6, r * 0.01))
        for quarter in [0.25, 0.75] {
            context.stroke(
                InstrumentCase.circle(c, plot * quarter),
                with: .color(ink.opacity(0.6)),
                style: StrokeStyle(lineWidth: max(0.5, r * 0.008), lineCap: .round, dash: [0, r * 0.03])
            )
        }

        // Cross hairs to the 1 g ring, ticked every 0.05 g: short, longer at each 0.1 g,
        // longest at 0.5.
        var hairs = Path()
        hairs.move(to: CGPoint(x: c.x - plot, y: c.y))
        hairs.addLine(to: CGPoint(x: c.x + plot, y: c.y))
        hairs.move(to: CGPoint(x: c.x, y: c.y - plot))
        hairs.addLine(to: CGPoint(x: c.x, y: c.y + plot))
        context.stroke(hairs, with: .color(ink.opacity(0.85)), lineWidth: max(0.6, r * 0.01))

        var fine = Path(), ticks = Path(), halves = Path()
        for step in 1...19 {
            let d = plot * CGFloat(step) / 20
            let half: CGFloat = step == 10 ? r * 0.04 : step.isMultiple(of: 2) ? r * 0.024 : r * 0.013
            var path = Path()
            for sign in [-1.0, 1.0] {
                let s = CGFloat(sign)
                path.move(to: CGPoint(x: c.x + s * d, y: c.y - half))
                path.addLine(to: CGPoint(x: c.x + s * d, y: c.y + half))
                path.move(to: CGPoint(x: c.x - half, y: c.y + s * d))
                path.addLine(to: CGPoint(x: c.x + half, y: c.y + s * d))
            }
            if step == 10 { halves.addPath(path) } else if step.isMultiple(of: 2) { ticks.addPath(path) } else { fine.addPath(path) }
        }
        context.stroke(fine, with: .color(ink.opacity(0.7)), lineWidth: max(0.4, r * 0.007))
        context.stroke(ticks, with: .color(ink.opacity(0.9)), lineWidth: max(0.5, r * 0.01))
        context.stroke(halves, with: .color(ink), lineWidth: max(0.6, r * 0.013))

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

        // The rings' values above the right-hand axis, as on a scale.
        // The 1 g value sits just outside its ring, which would cross it.
        for (value, text) in [(0.25, ".25"), (0.5, ".5"), (0.75, ".75")] {
            print(text, size: 0.05, at: CGPoint(x: c.x + plot * CGFloat(value), y: c.y - r * 0.075), opacity: 0.9)
        }
        print("1G", size: 0.05, at: CGPoint(x: c.x + plot + r * 0.06, y: c.y - r * 0.075), opacity: 0.9)

        // The figure windows, black recesses with a lip, labelled on the side away from
        // the axis.
        for window in GForceGauge.Window.allCases {
            let rect = window.rect(c, r)
            let recess = Path(roundedRect: rect, cornerRadius: r * 0.015)
            context.fill(recess, with: .color(Color(white: 0.03)))
            context.stroke(recess, with: .linearGradient(
                Gradient(colors: [.black.opacity(0.6), .white.opacity(0.35)]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            ), lineWidth: max(0.5, r * 0.006))
            let above = window.center.y < 0
            print(window.label, size: 0.045, at: CGPoint(
                x: rect.midX, y: above ? rect.minY - r * 0.04 : rect.maxY + r * 0.04
            ), opacity: 0.8)
        }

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

/// The live g-forces in the figure windows: the total, then sideways and along the car with
/// an arrow pointing the way the car is pushed. Dashes without a reading.
private struct LiveFigures: View {
    let look: DashLook
    let reading: GReading?

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let ink = look.needle
            for window in GForceGauge.Window.allCases {
                let rect = window.rect(c, r)
                let value: Double?
                var arrow: CGFloat?
                switch window {
                case .total:
                    value = reading?.magnitude
                case .lateral:
                    value = reading.map { abs($0.lateral) }
                    // Right is 0, left is 180°.
                    if let reading, abs(reading.lateral) >= 0.02 { arrow = reading.lateral > 0 ? 0 : .pi }
                case .longitudinal:
                    value = reading.map { abs($0.longitudinal) }
                    // Up for speeding up, down for braking.
                    if let reading, abs(reading.longitudinal) >= 0.02 { arrow = reading.longitudinal > 0 ? -.pi / 2 : .pi / 2 }
                }
                let figureX = window == .total ? rect.midX : rect.minX + rect.width * 0.42
                context.draw(
                    Text(verbatim: value.map(GForceGauge.figure) ?? "—")
                        .font(look.figureFont(r * 0.09))
                        .monospacedDigit()
                        .foregroundStyle(ink.opacity(value == nil ? 0.4 : 0.95)),
                    at: CGPoint(x: figureX, y: rect.midY)
                )
                if let arrow {
                    let tip = r * 0.032
                    let at = CGPoint(x: rect.maxX - rect.width * 0.14, y: rect.midY)
                    var triangle = Path()
                    for corner in 0..<3 {
                        let a = arrow + CGFloat(corner) * 2 * .pi / 3
                        let point = CGPoint(x: at.x + tip * cos(a), y: at.y + tip * sin(a))
                        if corner == 0 { triangle.move(to: point) } else { triangle.addLine(to: point) }
                    }
                    triangle.closeSubpath()
                    context.fill(triangle, with: .color(look.printing))
                }
            }
        }
        .allowsHitTesting(false)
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
