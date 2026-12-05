import SwiftUI

/// The dash of a period roadster seen from the driver's seat, below the windscreen: the
/// chrome foot of the screen frame, the body's paint beyond the glass, a padded black roll
/// held by chrome screws, the instruments set in black vinyl, and the wood-rimmed wheel in
/// front of them, turning as the car turned.
///
/// As from the seat of a real car, the rev counter and the speedometer show through the
/// wheel, between the top of the rim and the spokes, and the small instruments sit outside
/// the rim. The wheel hangs out of the bottom of the view; whatever comes next in a stack
/// covers the rest of it, as the driver's own lap would.
struct CockpitDash: View {
    var readings: DashReadings
    var maxRPM: Double
    var redline: Double
    var dialName: String
    var speedUnit: SpeedUnit
    var temperatureUnit: TemperatureUnit
    var paint: BodyColour
    /// Steering wheel angle in degrees, positive to the right.
    var steering: Double
    /// A note on the fascia above the instruments, such as that the drive has no ignition data.
    var plate: String?
    /// Diameter of the rev counter and the speedometer, in points.
    var size: CGFloat
    /// Points of dash below the instruments: enough to show the wheel's hub, or room for
    /// controls laid over the lower part of the wheel.
    var footroom: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let layout = CockpitLayout(width: proxy.size.width, size: size)
            let middle = proxy.size.width / 2
            ZStack(alignment: .topLeading) {
                DashShell(layout: layout, paint: paint.color, highlight: paint.highlight, shade: paint.shade)
                InstrumentCluster(
                    readings: readings, maxRPM: maxRPM, redline: redline, dialName: dialName,
                    speedUnit: speedUnit, temperatureUnit: temperatureUnit, size: size,
                    large: layout.large, small: layout.small
                )
                if let plate {
                    Text(plate)
                        .font(Vintage.font(size * 0.06))
                        .tracking(size * 0.01)
                        .foregroundStyle(Vintage.ivory.opacity(0.45))
                        .position(x: middle, y: layout.plateLine)
                }
                SteeringWheel(angle: steering)
                    .frame(width: 2 * layout.wheelRadius, height: 2 * layout.wheelRadius)
                    .position(x: middle, y: layout.wheelCentre)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .frame(height: Self.height(size: size, footroom: footroom))
        .accessibilityElement(children: .contain)
    }

    /// Height of the dash for instruments of `size`, with `footroom` points below them.
    static func height(size: CGFloat, footroom: CGFloat) -> CGFloat {
        size * CockpitLayout.instrumentsBottom + footroom
    }

    /// The largest instruments for a dash `width` across and `height` high, including
    /// `footroom` points plus `footroomSizes` instrument diameters below the instruments,
    /// up to a size that suits an iPad.
    static func size(width: CGFloat, height: CGFloat, footroom: CGFloat = 0, footroomSizes: CGFloat = 0) -> CGFloat {
        // The layout scales with the size, but for the curve of the roll; measure once and
        // scale to fit.
        let trial = max(1, (width - 16) / 3.8)
        let across = trial * (width / 2 - 6) / CockpitLayout(width: width, size: trial).halfWidth
        let down = (height - footroom) / (CockpitLayout.instrumentsBottom + footroomSizes)
        return max(44, min(across, down, 150))
    }
}

/// Where everything sits on a dash `width` across with large instruments of `size`, in
/// points down from the top of the dash and, for x, out from its middle. The instruments'
/// centres are for the right-hand ones; the left-hand ones mirror them.
nonisolated struct CockpitLayout: Equatable, Sendable {
    let width: CGFloat
    let size: CGFloat
    /// How much lower the roll is at the sides than at the middle.
    let arch: CGFloat
    let railBottom: CGFloat
    let rollTop: CGFloat
    let rollBottom: CGFloat
    let wheelCentre: CGFloat
    let wheelRadius: CGFloat
    let large: CGPoint
    let small: CGPoint
    /// The pull knob (left) and the ignition lock (right).
    let fitting: CGPoint
    let plateLine: CGFloat

    // In large-instrument diameters.

    /// The chrome foot of the windscreen frame.
    static let rail: CGFloat = 0.045
    /// Paint beyond the glass, above the roll at the middle; more of it at the sides,
    /// where the roll curves down.
    static let scuttle: CGFloat = 0.1
    /// The padded roll along the top of the dash.
    static let roll: CGFloat = 0.28
    static let rimRadius: CGFloat = 1.8
    /// How far above the wheel's centre the large instruments' centres are: low enough to
    /// clear the top of the rim, high enough to clear the spokes.
    static let largeRise: CGFloat = 0.92
    static let largeApart: CGFloat = 0.525
    /// Gaps between the small instruments and the roll above and the rim beside them.
    static let smallBelowRoll: CGFloat = 0.07
    static let smallBesideRim: CGFloat = 0.05
    /// From the top of the dash to the large instruments' lower edge.
    static let instrumentsBottom: CGFloat = rail + scuttle + roll + rimRadius - largeRise + 0.5 + 0.04

    init(width: CGFloat, size b: CGFloat) {
        self.width = width
        self.size = b
        arch = min(width * 0.035, b * 0.25)
        railBottom = b * Self.rail
        rollTop = railBottom + b * Self.scuttle
        rollBottom = rollTop + b * Self.roll
        // The top of the rim just under the roll.
        wheelRadius = b * Self.rimRadius
        wheelCentre = rollBottom + wheelRadius
        large = CGPoint(x: b * Self.largeApart, y: wheelCentre - b * Self.largeRise)

        // The small instruments just under the roll, as close in as the rim allows. The
        // roll is a little lower where they end up, so settle that over a few rounds.
        let smallRadius = b * InstrumentCluster.smallSize / 2
        let smallReach = wheelRadius + smallRadius + b * Self.smallBesideRim
        var smallX = b * 1.6
        var smallY = rollBottom
        for _ in 0..<4 {
            smallY = rollBottom + Self.drop(smallX, width: width, arch: arch) + b * Self.smallBelowRoll + smallRadius
            let rise = wheelCentre - smallY
            smallX = max(large.x + b * 0.5 + smallRadius + b * 0.05, (smallReach * smallReach - rise * rise).squareRoot())
        }
        small = CGPoint(x: smallX, y: smallY)

        // A knob and the lock below them, also clear of the rim.
        let fittingY = smallY + smallRadius + b * 0.24
        let fittingReach = wheelRadius + b * 0.16
        let fittingRise = wheelCentre - fittingY
        fitting = CGPoint(x: max(smallX, (fittingReach * fittingReach - fittingRise * fittingRise).squareRoot()), y: fittingY)

        // Between the inside of the rim at the top and the large instruments.
        let rimInside = wheelCentre - wheelRadius * (1 - SteeringWheel.rimWidth)
        plateLine = (rimInside + large.y - b / 2) / 2
    }

    /// Half the width the instruments need, out to the small ones' edges.
    var halfWidth: CGFloat { small.x + size * (InstrumentCluster.smallSize / 2 + 0.03) }

    /// How much lower the roll is `x` from the middle.
    func drop(_ x: CGFloat) -> CGFloat {
        Self.drop(x, width: width, arch: arch)
    }

    static func drop(_ x: CGFloat, width: CGFloat, arch: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let t = 2 * x / width
        return arch * t * t
    }
}

/// Everything of the dash that doesn't move: rail, scuttle, roll and fascia.
private struct DashShell: View {
    var layout: CockpitLayout
    var paint: Color
    var highlight: Color
    var shade: Color

    var body: some View {
        Canvas { [layout, paint, highlight, shade] context, canvas in
            let b = layout.size
            let w = canvas.width, h = canvas.height
            let arch = layout.arch
            let railBottom = layout.railBottom
            let rollTop = layout.rollTop
            let rollBottom = layout.rollBottom

            /// A line across the dash, `y` down at the middle and lower towards the sides.
            func across(_ y: CGFloat) -> [CGPoint] {
                (0...48).map { i in
                    let x = w * CGFloat(i) / 48
                    return CGPoint(x: x, y: y + layout.drop(x - w / 2))
                }
            }
            func line(_ y: CGFloat) -> Path {
                var path = Path()
                path.addLines(across(y))
                return path
            }

            // Fascia: black vinyl from under the roll down.
            var fascia = Path()
            fascia.addLines(across(rollBottom - 1))
            fascia.addLine(to: CGPoint(x: w, y: h))
            fascia.addLine(to: CGPoint(x: 0, y: h))
            fascia.closeSubpath()
            context.fill(fascia, with: .linearGradient(
                Gradient(colors: [Color(white: 0.1), Color(white: 0.055), Color(white: 0.03)]),
                startPoint: CGPoint(x: 0, y: rollBottom), endPoint: CGPoint(x: 0, y: h)
            ))
            do {
                var vinyl = context
                vinyl.clip(to: fascia)
                Grain.draw(&vinyl, in: CGRect(x: 0, y: rollBottom - 1, width: w, height: h - rollBottom + 1))
                // The roll's shadow on the panel below it.
                vinyl.addFilter(.blur(radius: b * 0.035))
                vinyl.stroke(line(rollBottom + b * 0.02), with: .color(.black.opacity(0.75)), lineWidth: b * 0.08)
            }

            // Scuttle: the body's paint beyond the glass, between the rail and the roll.
            var scuttle = Path()
            scuttle.move(to: CGPoint(x: 0, y: railBottom - 1))
            scuttle.addLine(to: CGPoint(x: w, y: railBottom - 1))
            for point in across(rollTop + 1).reversed() { scuttle.addLine(to: point) }
            scuttle.closeSubpath()
            context.fill(scuttle, with: .linearGradient(
                Gradient(stops: [
                    .init(color: highlight, location: 0),
                    .init(color: paint, location: 0.35),
                    .init(color: shade, location: 1),
                ]),
                startPoint: CGPoint(x: 0, y: railBottom), endPoint: CGPoint(x: 0, y: rollTop + arch)
            ))
            do {
                // The sky in the paint.
                var gloss = context
                gloss.clip(to: scuttle)
                gloss.addFilter(.blur(radius: b * 0.012))
                var streak = Path()
                streak.move(to: CGPoint(x: w * 0.08, y: railBottom + b * 0.03))
                streak.addLine(to: CGPoint(x: w * 0.92, y: railBottom + b * 0.03))
                gloss.stroke(streak, with: .linearGradient(
                    Gradient(colors: [.white.opacity(0), .white.opacity(0.35), .white.opacity(0.1), .white.opacity(0.3), .white.opacity(0)]),
                    startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: w, y: 0)
                ), lineWidth: b * 0.022)
            }

            // The padded roll: dark vinyl rounded towards the light, shaded underneath.
            var roll = Path()
            roll.addLines(across(rollTop))
            for point in across(rollBottom).reversed() { roll.addLine(to: point) }
            roll.closeSubpath()
            context.fill(roll, with: .color(Color(white: 0.08)))
            do {
                var padding = context
                padding.clip(to: roll)
                var soft = padding
                soft.addFilter(.blur(radius: b * 0.04))
                soft.stroke(line(rollTop + b * 0.09), with: .color(Color(white: 0.26)), lineWidth: b * 0.1)
                soft.stroke(line(rollBottom), with: .color(.black.opacity(0.85)), lineWidth: b * 0.14)
                var sharp = padding
                sharp.addFilter(.blur(radius: b * 0.006))
                sharp.stroke(line(rollTop + b * 0.045), with: .color(.white.opacity(0.4)), lineWidth: b * 0.018)
                Grain.draw(&padding, in: CGRect(x: 0, y: rollTop, width: w, height: rollBottom - rollTop + arch), spacing: 18, seed: 0x4011)
            }
            // The crease where the roll tucks in over the panel, the panel's edge catching light.
            context.stroke(line(rollBottom + 1), with: .color(.white.opacity(0.1)), lineWidth: 1)
            context.stroke(line(rollBottom - 0.5), with: .color(.black), lineWidth: 1.5)
            // Chrome screws holding the roll, along its lower edge.
            let spacing = b * 0.62
            let screwLine = rollBottom - b * 0.07
            var random = SplitMix(seed: 0x5C2E)
            var offset = spacing / 2
            while offset < w / 2 - b * 0.15 {
                for x in [w / 2 - offset, w / 2 + offset] {
                    let y = screwLine + layout.drop(x - w / 2)
                    drawScrew(&context, at: CGPoint(x: x, y: y), radius: b * 0.024, slot: Double(random.unit()) * 180)
                }
                offset += spacing
            }

            // Beside the wheel: a pull knob on the left, the ignition lock with its key on the right.
            let fitting = layout.fitting
            if w / 2 - fitting.x > b * 0.12 {
                drawKnob(&context, at: CGPoint(x: w / 2 - fitting.x, y: fitting.y), radius: b * 0.075)
                drawIgnitionLock(&context, at: CGPoint(x: w / 2 + fitting.x, y: fitting.y), radius: b * 0.085)
            }

            // The chrome foot of the windscreen frame.
            let rail = Path(CGRect(x: 0, y: 0, width: w, height: railBottom))
            context.fill(rail, with: .linearGradient(
                Gradient(stops: [
                    .init(color: Vintage.chrome(0.95), location: 0),
                    .init(color: Vintage.chrome(0.4), location: 0.45),
                    .init(color: Vintage.chrome(0.85), location: 0.7),
                    .init(color: Vintage.chrome(0.2), location: 1),
                ]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: railBottom)
            ))
            var edge = Path()
            edge.move(to: CGPoint(x: 0, y: railBottom))
            edge.addLine(to: CGPoint(x: w, y: railBottom))
            context.stroke(edge, with: .color(.black.opacity(0.6)), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A black pull knob in a chrome bezel, seen end on.
    private func drawKnob(_ context: inout GraphicsContext, at p: CGPoint, radius: CGFloat) {
        var shadow = context
        shadow.addFilter(.shadow(color: .black.opacity(0.7), radius: radius * 0.25, x: radius * 0.1, y: radius * 0.3))
        shadow.fill(InstrumentCase.circle(p, radius), with: .conicGradient(Vintage.chromeStops, center: p, angle: .degrees(-90)))
        context.fill(InstrumentCase.circle(p, radius * 0.74), with: .radialGradient(
            Gradient(colors: [Color(white: 0.3), Color(white: 0.04)]),
            center: CGPoint(x: p.x - radius * 0.25, y: p.y - radius * 0.3), startRadius: 0, endRadius: radius * 0.8
        ))
        context.stroke(InstrumentCase.circle(p, radius * 0.4), with: .color(Vintage.ivory.opacity(0.25)), lineWidth: max(0.5, radius * 0.05))
    }

    /// The ignition lock, chrome round a black barrel, the key in it turned to on.
    private func drawIgnitionLock(_ context: inout GraphicsContext, at p: CGPoint, radius: CGFloat) {
        var shadow = context
        shadow.addFilter(.shadow(color: .black.opacity(0.7), radius: radius * 0.25, x: radius * 0.1, y: radius * 0.3))
        shadow.fill(InstrumentCase.circle(p, radius), with: .conicGradient(Vintage.chromeStops, center: p, angle: .degrees(-90)))
        context.fill(InstrumentCase.circle(p, radius * 0.72), with: .radialGradient(
            Gradient(colors: [Vintage.chrome(0.55), Vintage.chrome(0.2)]),
            center: CGPoint(x: p.x - radius * 0.2, y: p.y - radius * 0.25), startRadius: 0, endRadius: radius * 0.75
        ))
        var key = context
        key.translateBy(x: p.x, y: p.y)
        key.rotate(by: .degrees(35))
        key.addFilter(.shadow(color: .black.opacity(0.6), radius: radius * 0.15, x: radius * 0.08, y: radius * 0.2))
        // The key's head, standing out of the lock towards the driver.
        let head = Path(roundedRect: CGRect(x: -radius * 0.3, y: -radius * 1.05, width: radius * 0.6, height: radius * 1.25), cornerRadius: radius * 0.28)
        key.fill(head, with: .linearGradient(
            Gradient(colors: [Color(white: 0.24), Color(white: 0.06)]),
            startPoint: CGPoint(x: -radius * 0.3, y: 0), endPoint: CGPoint(x: radius * 0.3, y: 0)
        ))
        key.fill(InstrumentCase.circle(CGPoint(x: 0, y: -radius * 0.72), radius * 0.1), with: .color(Vintage.chrome(0.7)))
    }

    private func drawScrew(_ context: inout GraphicsContext, at p: CGPoint, radius: CGFloat, slot: Double) {
        let head = InstrumentCase.circle(p, radius)
        context.fill(InstrumentCase.circle(CGPoint(x: p.x + radius * 0.15, y: p.y + radius * 0.3), radius * 1.1), with: .color(.black.opacity(0.5)))
        context.fill(head, with: .radialGradient(
            Gradient(colors: [Vintage.chrome(1), Vintage.chrome(0.5), Vintage.chrome(0.15)]),
            center: CGPoint(x: p.x - radius * 0.35, y: p.y - radius * 0.4), startRadius: 0, endRadius: radius * 1.4
        ))
        var cut = Path()
        let angle = slot * .pi / 180
        cut.move(to: CGPoint(x: p.x - radius * 0.75 * cos(angle), y: p.y - radius * 0.75 * sin(angle)))
        cut.addLine(to: CGPoint(x: p.x + radius * 0.75 * cos(angle), y: p.y + radius * 0.75 * sin(angle)))
        context.stroke(cut, with: .color(.black.opacity(0.7)), lineWidth: max(0.6, radius * 0.22))
    }
}

/// The windscreen frame's chrome side posts, leaning in towards the top, over the view
/// through the glass.
struct WindscreenPillars: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let base = Self.width(for: w)
            let lean = min(26, w * 0.035)
            for side in [-1.0, 1.0] {
                // Measured in from the screen's edge on this side.
                func point(_ inset: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: side < 0 ? inset : w - inset, y: y)
                }
                var post = Path()
                post.move(to: point(-1, h))
                post.addLine(to: point(base, h))
                post.addLine(to: point(lean + base * 0.7, 0))
                post.addLine(to: point(lean, 0))
                post.closeSubpath()
                var shadow = context
                shadow.addFilter(.shadow(color: .black.opacity(0.5), radius: 3, x: -side * 1.5, y: 0))
                shadow.fill(post, with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Vintage.chrome(0.25), location: 0),
                        .init(color: Vintage.chrome(0.95), location: 0.35),
                        .init(color: Vintage.chrome(0.5), location: 0.6),
                        .init(color: Vintage.chrome(0.15), location: 1),
                    ]),
                    startPoint: point(lean * 0.5, h * 0.5), endPoint: point(lean * 0.5 + base, h * 0.5)
                ))
                // Black rubber seal along the glass.
                var seal = Path()
                seal.move(to: point(base, h))
                seal.addLine(to: point(lean + base * 0.7, 0))
                context.stroke(seal, with: .color(.black.opacity(0.8)), lineWidth: 1.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The posts' width at the bottom, for keeping buttons clear of them.
    static func width(for screenWidth: CGFloat) -> CGFloat {
        min(16, max(8, screenWidth * 0.028))
    }
}

#Preview("Cockpit") {
    let readings = DashReadings(
        rpm: 3150, peakRPM: 4400, speed: 26, voltage: 14.1, temperature: 52, advance: 31.4,
        trip: 12_340, odometer: 34_020
    )
    VStack(spacing: 0) {
        LinearGradient(colors: [Color(red: 0.45, green: 0.6, blue: 0.8), Color(red: 0.75, green: 0.8, blue: 0.7)], startPoint: .top, endPoint: .bottom)
            .overlay { WindscreenPillars() }
        CockpitDash(
            readings: readings, maxRPM: 6000, redline: 5500, dialName: "TUNEDASH",
            speedUnit: .kilometersPerHour, temperatureUnit: .celsius, paint: .standard, steering: 0,
            plate: "NO IGNITION DATA", size: 100, footroom: 90
        )
        Color(white: 0.03)
            .frame(height: 110)
    }
    .ignoresSafeArea()
}
