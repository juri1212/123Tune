import SwiftUI

/// Small auxiliary instrument in the style of the period 52 mm gauges: the needle hangs
/// from a pivot just above the centre and sweeps a flat scale across the lower half, under
/// the printed symbol and name. With no data the needle rests on its stop, left of the scale.
struct SmallGauge: View {
    struct Scale: Equatable {
        var range: ClosedRange<Double>
        /// Distance between ticks.
        var step: Double
        /// Values printed on the dial. Their ticks are long.
        var numerals: [Double]
        /// Bands printed red, such as a flat battery or overcharging.
        var redZones: [ClosedRange<Double>] = []

        /// Position on the scale from 0 to 1, a little beyond either end where the stops are.
        func fraction(_ value: Double) -> Double {
            let span = range.upperBound - range.lowerBound
            guard span > 0 else { return 0 }
            return min(max((value - range.lowerBound) / span, -SmallGauge.stop), 1 + SmallGauge.stop)
        }
    }

    /// What's printed on the dial.
    struct Face: Equatable {
        var symbol: String
        var title: String
        var unit: String?
        var scale: Scale
    }

    var face: Face
    /// In the face's unit; nil when there's no data.
    var value: Double?
    var accessibilityName: String
    /// The value as VoiceOver reads it, such as `13.8 V`.
    var reading: String?

    @Environment(\.dashLook) private var look

    /// Needle angle at the low end of the scale (lower left), 0° pointing right and
    /// angles growing clockwise. The scale runs anticlockwise from there to lower right.
    static let startAngle = 135.0
    static let sweep = 90.0
    /// How far past each end of the scale the needle can go, as a fraction of the sweep.
    static let stop = 0.04

    static func angle(_ fraction: Double) -> Angle {
        .degrees(startAngle - sweep * fraction)
    }

    private var needleAngle: Angle {
        Self.angle(value.map(face.scale.fraction) ?? -Self.stop)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let r = size / 2
            ZStack {
                SmallDial(face: face, look: look)
                needle(r)
                    .offset(y: r * SmallDial.pivotY)
                hub(r)
                    .offset(y: r * SmallDial.pivotY)
                glass(r)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(reading ?? "No data")
    }

    /// Thin cream pointer with a short black tail, as on the period gauges.
    private func needle(_ r: CGFloat) -> some View {
        NeedleShape(tail: 0.09, root: 0.032, tip: 0.016, length: SmallDial.needleLength)
            .fill(LinearGradient(
                stops: [
                    .init(color: Vintage.ink, location: 0),
                    .init(color: Vintage.ink, location: 0.5),
                    .init(color: look.needle, location: 0.5),
                    .init(color: look.needle, location: 1),
                ],
                startPoint: .leading, endPoint: .trailing
            ))
            .frame(width: 2 * r, height: 2 * r)
            .rotationEffect(needleAngle)
            .shadow(color: .black.opacity(0.6), radius: r * 0.02, x: r * 0.015, y: r * 0.03)
            .animation(.interpolatingSpring(stiffness: 70, damping: 14), value: needleAngle)
    }

    private func hub(_ r: CGFloat) -> some View {
        SmallHub(look: look, r: r, size: 0.17)
    }

    /// Faint reflection on the glass.
    private func glass(_ r: CGFloat) -> some View {
        Circle()
            .fill(LinearGradient(
                colors: [.white.opacity(0.1), .white.opacity(0.02), .clear],
                startPoint: .topLeading, endPoint: .center
            ))
            .frame(width: 2 * r * SmallDial.faceRadius, height: 2 * r * SmallDial.faceRadius)
            .allowsHitTesting(false)
    }
}

extension SmallGauge {
    static func temperature(celsius: Double?, unit: TemperatureUnit) -> SmallGauge {
        let value = celsius.map(unit.value(celsius:))
        return SmallGauge(
            face: Face(symbol: "thermometer.medium", title: "TEMP", unit: unit.symbol, scale: .temperature(unit)),
            value: value,
            accessibilityName: "Temperature",
            reading: value.map { String(format: "%.0f ", $0) + unit.symbol }
        )
    }

    static func battery(volts: Double?) -> SmallGauge {
        SmallGauge(
            face: Face(symbol: "minus.plus.batteryblock", title: "VOLTS", scale: .battery),
            value: volts,
            accessibilityName: "Battery",
            reading: volts.map { String(format: "%.1f V", $0) }
        )
    }

    static func advance(degrees: Double?) -> SmallGauge {
        SmallGauge(
            face: Face(symbol: "timer", title: "ADVANCE", unit: "°BTDC", scale: Scale(range: 0...50, step: 5, numerals: [0, 25, 50])),
            value: degrees,
            accessibilityName: "Ignition advance",
            reading: degrees.map { String(format: "%.1f° before top dead centre", $0) }
        )
    }
}

extension SmallGauge.Scale {
    /// Volts, with a flat battery and overcharging in red.
    static let battery = Self(range: 10...16, step: 1, numerals: [11, 13, 15], redZones: [10...11, 15...16])

    static func temperature(_ unit: TemperatureUnit) -> Self {
        switch unit {
        case .celsius: Self(range: 0...120, step: 10, numerals: [0, 60, 120])
        case .fahrenheit: Self(range: 40...240, step: 20, numerals: [40, 140, 240])
        }
    }
}

/// Static part of a small gauge: bezel, face, red bands, ticks, numerals and printing.
private struct SmallDial: View {
    let face: SmallGauge.Face
    let look: DashLook

    /// Fractions of the gauge radius. The scale radii are measured from the pivot.
    static let faceRadius: CGFloat = 0.87
    static let pivotY: CGFloat = -0.16
    static let tickOuter: CGFloat = 0.9
    static let majorTickInner: CGFloat = 0.75
    static let minorTickInner: CGFloat = 0.82
    static let numeralRadius: CGFloat = 0.58
    static let needleLength: CGFloat = 0.85

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)

            InstrumentCase.drawBezel(&context, center: c, radius: r, faceRadius: Self.faceRadius)
            look.drawSmallFace(&context, center: c, radius: r, faceRadius: Self.faceRadius)
            let pivot = CGPoint(x: c.x, y: c.y + r * Self.pivotY)
            drawRedZones(&context, pivot, r)
            drawScale(&context, pivot, r)
            drawPrinting(&context, c, r)
        }
    }

    private func drawRedZones(_ context: inout GraphicsContext, _ pivot: CGPoint, _ r: CGFloat) {
        let radius = r * (Self.tickOuter + Self.minorTickInner) / 2
        for zone in face.scale.redZones {
            var band = Path()
            // Angles shrink as the value grows, so draw from the high end.
            band.addArc(
                center: pivot, radius: radius,
                startAngle: angle(zone.upperBound), endAngle: angle(zone.lowerBound),
                clockwise: false
            )
            context.stroke(band, with: .color(look.warning.opacity(0.9)), lineWidth: r * (Self.tickOuter - Self.minorTickInner))
        }
    }

    private func drawScale(_ context: inout GraphicsContext, _ pivot: CGPoint, _ r: CGFloat) {
        let scale = face.scale
        let tolerance = scale.step / 100
        for value in stride(from: scale.range.lowerBound, through: scale.range.upperBound + tolerance, by: scale.step) {
            let major = scale.numerals.contains { abs($0 - value) < tolerance }
            let inner = major ? Self.majorTickInner : Self.minorTickInner
            let width = r * (major ? 0.045 : 0.03)
            var bar = context
            bar.translateBy(x: pivot.x, y: pivot.y)
            bar.rotate(by: angle(value))
            bar.fill(
                Path(roundedRect: CGRect(x: r * inner, y: -width / 2, width: r * (Self.tickOuter - inner), height: width), cornerRadius: width * 0.2),
                with: .color(look.printing.opacity(major ? 0.95 : 0.85))
            )
        }

        for value in scale.numerals {
            let a = angle(value).radians
            let numeral = Text("\(Int(value))")
                .font(look.figureFont(r * 0.21))
                .foregroundStyle(look.printing)
            context.draw(numeral, at: CGPoint(x: pivot.x + r * Self.numeralRadius * cos(a), y: pivot.y + r * Self.numeralRadius * sin(a)))
        }
    }

    /// Symbol, name and unit, stacked above the pivot.
    private func drawPrinting(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        context.draw(
            Text(Image(systemName: face.symbol))
                .font(.system(size: r * 0.2, weight: .light))
                .foregroundStyle(look.printing.opacity(0.9)),
            at: CGPoint(x: c.x, y: c.y - r * 0.65)
        )
        context.draw(
            Text(face.title)
                .font(look.figureFont(r * 0.14))
                .tracking(r * 0.02)
                .foregroundStyle(look.printing),
            at: CGPoint(x: c.x, y: c.y - r * (face.unit == nil ? 0.41 : 0.46))
        )
        if let unit = face.unit {
            context.draw(
                Text(unit)
                    .font(look.figureFont(r * 0.11))
                    .foregroundStyle(look.printing.opacity(0.85)),
                at: CGPoint(x: c.x, y: c.y - r * 0.32)
            )
        }
    }

    private func angle(_ value: Double) -> Angle {
        SmallGauge.angle(face.scale.fraction(value))
    }
}

#Preview("Running") {
    HStack(spacing: 12) {
        SmallGauge.temperature(celsius: 68, unit: .celsius)
        SmallGauge.battery(volts: 14.1)
        SmallGauge.advance(degrees: 28.4)
    }
    .padding()
    .background(Color.black)
}

#Preview("Fahrenheit, no data") {
    HStack(spacing: 12) {
        SmallGauge.temperature(celsius: 68, unit: .fahrenheit)
        SmallGauge.battery(volts: nil)
        SmallGauge.advance(degrees: nil)
    }
    .padding()
    .background(Color.black)
}

#Preview("German look") {
    HStack(spacing: 12) {
        SmallGauge.temperature(celsius: 68, unit: .celsius)
        SmallGauge.battery(volts: 14.1)
        SmallGauge.advance(degrees: nil)
    }
    .environment(\.dashLook, .german)
    .padding()
    .background(Color.black)
}
