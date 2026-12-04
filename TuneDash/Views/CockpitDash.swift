import SwiftUI

/// The dash of a period roadster seen from the driver's seat, below the windscreen: the
/// chrome foot of the screen frame, the red scuttle beyond the glass, a padded black roll
/// held by chrome screws, the instruments set in black vinyl, and the wood-rimmed wheel in
/// front of them, turning as the car turned.
///
/// The wheel hangs out of the bottom of the view; whatever comes next in a stack covers
/// the rest of it, as the driver's own lap would.
struct CockpitDash: View {
    var readings: DashReadings
    var maxRPM: Double
    var redline: Double
    var dialName: String
    var speedUnit: SpeedUnit
    var temperatureUnit: TemperatureUnit
    /// Steering wheel angle in degrees, positive to the right.
    var steering: Double
    /// A note on the fascia under the instruments, such as that the drive has no ignition data.
    var plate: String?
    /// Diameter of the rev counter and the speedometer, in points.
    var size: CGFloat
    /// Down to the wheel's hub, or only to where its upper spokes meet the rim, where
    /// there's little height.
    var showsHub: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let arch = Self.arch(width: width, size: size)
            ZStack(alignment: .top) {
                DashShell(size: size)
                InstrumentCluster(
                    readings: readings, maxRPM: maxRPM, redline: redline, dialName: dialName,
                    speedUnit: speedUnit, temperatureUnit: temperatureUnit, size: size,
                    drop: { x in Self.drop(x, width: width, arch: arch) }
                )
                .offset(y: size * Self.clusterTop)
                if let plate {
                    Text(plate)
                        .font(Vintage.font(size * 0.075))
                        .tracking(size * 0.012)
                        .foregroundStyle(Vintage.ivory.opacity(0.45))
                        .position(x: width / 2, y: size * Self.plateLine)
                }
                SteeringWheel(angle: steering)
                    .frame(width: 2 * size * Self.wheelRadius, height: 2 * size * Self.wheelRadius)
                    .position(x: width / 2, y: size * Self.wheelCentre)
            }
            .frame(width: width, height: proxy.size.height, alignment: .top)
        }
        .frame(height: Self.height(size: size, showsHub: showsHub))
        .accessibilityElement(children: .contain)
    }

    // MARK: - Proportions

    // Depths from the top of the dash, in large-instrument diameters.

    /// The chrome foot of the windscreen frame.
    static let rail: CGFloat = 0.045
    /// Red paint beyond the glass, above the roll at the middle; more of it at the sides,
    /// where the roll curves down.
    static let scuttle: CGFloat = 0.1
    /// The padded roll along the top of the dash.
    static let roll: CGFloat = 0.28
    static let clusterTop: CGFloat = rail + scuttle + roll + 0.1
    static let wheelRadius: CGFloat = 1.62
    /// How far the top of the rim covers the instruments' lower edge.
    static let wheelOverlap: CGFloat = 0.12
    static let wheelCentre: CGFloat = clusterTop + 1 - wheelOverlap + wheelRadius
    static let plateLine: CGFloat = clusterTop + 1 + 0.2

    /// Height of the dash for instruments of `size`: down to just below the wheel's hub, or
    /// to where the upper spokes meet the rim.
    static func height(size: CGFloat, showsHub: Bool) -> CGFloat {
        size * (showsHub ? wheelCentre + 0.06 : wheelCentre - 0.25 * wheelRadius)
    }

    /// The largest instruments that fit across `width` and in `height` for the whole dash,
    /// up to a size that suits an iPad.
    static func size(width: CGFloat, height: CGFloat, showsHub: Bool) -> CGFloat {
        let across = (width - 20) / InstrumentCluster.width
        let down = height / Self.height(size: 1, showsHub: showsHub)
        return max(44, min(across, down, 150))
    }

    /// How much lower the roll is at the sides than at the middle.
    nonisolated static func arch(width: CGFloat, size: CGFloat) -> CGFloat {
        min(width * 0.035, size * 0.25)
    }

    /// How much lower the roll is `x` from the middle of a dash `width` across.
    nonisolated static func drop(_ x: CGFloat, width: CGFloat, arch: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let t = 2 * x / width
        return arch * t * t
    }

    /// Period body colour for the scuttle.
    static let paint = Color(red: 0.62, green: 0.06, blue: 0.05)
    static let paintLight = Color(red: 0.86, green: 0.2, blue: 0.15)
    static let paintDark = Color(red: 0.3, green: 0.02, blue: 0.02)
}

/// Everything of the dash that doesn't move: rail, scuttle, roll and fascia.
private struct DashShell: View {
    var size: CGFloat

    var body: some View {
        Canvas { context, canvas in
            let b = size
            let w = canvas.width, h = canvas.height
            let arch = CockpitDash.arch(width: w, size: b)
            let railBottom = b * CockpitDash.rail
            let rollTop = railBottom + b * CockpitDash.scuttle
            let rollBottom = rollTop + b * CockpitDash.roll

            /// A line across the dash, `y` down at the middle and lower towards the sides.
            func across(_ y: CGFloat) -> [CGPoint] {
                (0...48).map { i in
                    let x = w * CGFloat(i) / 48
                    return CGPoint(x: x, y: y + CockpitDash.drop(x - w / 2, width: w, arch: arch))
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

            // Scuttle: red paint beyond the glass, between the rail and the roll.
            var scuttle = Path()
            scuttle.move(to: CGPoint(x: 0, y: railBottom - 1))
            scuttle.addLine(to: CGPoint(x: w, y: railBottom - 1))
            for point in across(rollTop + 1).reversed() { scuttle.addLine(to: point) }
            scuttle.closeSubpath()
            context.fill(scuttle, with: .linearGradient(
                Gradient(stops: [
                    .init(color: CockpitDash.paintLight, location: 0),
                    .init(color: CockpitDash.paint, location: 0.35),
                    .init(color: CockpitDash.paintDark, location: 1),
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
                    let y = screwLine + CockpitDash.drop(x - w / 2, width: w, arch: arch)
                    drawScrew(&context, at: CGPoint(x: x, y: y), radius: b * 0.024, slot: Double(random.unit()) * 180)
                }
                offset += spacing
            }

            // Beside the wheel: a pull knob on the left, the ignition lock with its key on the right.
            let fittings = b * (CockpitDash.clusterTop + 1.36)
            let beside = b * 1.36
            if w / 2 - beside > b * 0.12 {
                drawKnob(&context, at: CGPoint(x: w / 2 - beside, y: fittings), radius: b * 0.075)
                drawIgnitionLock(&context, at: CGPoint(x: w / 2 + beside, y: fittings), radius: b * 0.085)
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
            speedUnit: .kilometersPerHour, temperatureUnit: .celsius, steering: 12,
            plate: "NO IGNITION DATA", size: 112, showsHub: true
        )
        Color(white: 0.03)
            .frame(height: 110)
    }
    .ignoresSafeArea()
}
