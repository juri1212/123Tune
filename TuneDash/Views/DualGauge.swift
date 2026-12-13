import SwiftUI

/// Two readings in one small case, after the Smiths oil-and-water gauge on an
/// Austin-Healey dash: both needles turn on one pivot near the left edge, the upper one
/// rising over its scale, the lower one falling over its own. With no data a needle rests
/// on its stop next to the centre line.
struct DualGauge: View {
    /// One needle's scale and printing.
    struct Half: Equatable {
        var title: String
        var scale: SmallGauge.Scale
    }

    var upper: Half
    var lower: Half
    /// In each half's unit; nil when there's no data.
    var upperValue: Double?
    var lowerValue: Double?
    var accessibilityName: String
    /// Both readings as VoiceOver reads them.
    var reading: String

    @Environment(\.dashLook) private var look

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let r = size / 2
            ZStack {
                DualDial(upper: upper, lower: lower, look: look)
                needle(r, degrees: DualDial.angle(upperValue.map(upper.scale.fraction) ?? DualDial.rest, upper: true))
                needle(r, degrees: DualDial.angle(lowerValue.map(lower.scale.fraction) ?? DualDial.rest, upper: false))
                hub(r)
                Circle()
                    .fill(LinearGradient(
                        colors: [.white.opacity(0.1), .white.opacity(0.02), .clear],
                        startPoint: .topLeading, endPoint: .center
                    ))
                    .frame(width: 2 * r * DualDial.faceRadius, height: 2 * r * DualDial.faceRadius)
                    .allowsHitTesting(false)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(reading)
    }

    /// Thin cream pointer with a short black tail, turning about the pivot.
    private func needle(_ r: CGFloat, degrees: Double) -> some View {
        NeedleShape(tail: 0.14, root: 0.03, tip: 0.016, length: DualDial.needleLength)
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
            .rotationEffect(.degrees(degrees))
            .shadow(color: .black.opacity(0.6), radius: r * 0.02, x: r * 0.015, y: r * 0.03)
            .animation(.interpolatingSpring(stiffness: 70, damping: 14), value: degrees)
            .offset(x: r * DualDial.pivotX)
    }

    private func hub(_ r: CGFloat) -> some View {
        SmallHub(look: look, r: r, size: 0.19)
            .offset(x: r * DualDial.pivotX)
    }
}

extension DualGauge {
    /// Battery voltage above, the ignition unit's temperature below.
    static func batteryAndTemperature(volts: Double?, celsius: Double?, unit: TemperatureUnit) -> DualGauge {
        let temperature = celsius.map(unit.value(celsius:))
        let readings = [
            volts.map { String(format: "%.1f V", $0) } ?? "Battery no data",
            temperature.map { String(format: "%.0f ", $0) + unit.symbol } ?? "Temperature no data",
        ]
        return DualGauge(
            upper: Half(title: "VOLTS", scale: .battery),
            lower: Half(title: "TEMP " + unit.symbol, scale: .temperature(unit)),
            upperValue: volts,
            lowerValue: temperature,
            accessibilityName: "Battery and temperature",
            reading: readings.joined(separator: ", ")
        )
    }
}

/// Static part: bezel, face, both scales and the printing.
private struct DualDial: View {
    let upper: DualGauge.Half
    let lower: DualGauge.Half
    let look: DashLook

    /// Fractions of the gauge radius. Scale radii are measured from the pivot.
    static let faceRadius: CGFloat = 0.87
    static let pivotX: CGFloat = -0.56
    static let tickOuter: CGFloat = 1.08
    static let majorTickInner: CGFloat = 0.95
    static let minorTickInner: CGFloat = 1.01
    static let numeralRadius: CGFloat = 0.8
    static let needleLength: CGFloat = 1.04

    /// Each scale starts this far from the centre line and turns through `sweep`.
    static let startAngle = 14.0
    static let sweep = 36.0
    /// Where a needle rests without data, as a fraction of the sweep.
    static let rest = -0.12

    /// The upper needle turns anticlockwise (up) as its value grows, the lower one clockwise.
    static func angle(_ fraction: Double, upper: Bool) -> Double {
        let degrees = startAngle + sweep * min(max(fraction, rest), 1 + SmallGauge.stop)
        return upper ? -degrees : degrees
    }

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            InstrumentCase.drawBezel(&context, center: c, radius: r, faceRadius: Self.faceRadius)
            look.drawSmallFace(&context, center: c, radius: r, faceRadius: Self.faceRadius)
            let pivot = CGPoint(x: c.x + r * Self.pivotX, y: c.y)
            for (half, isUpper) in [(upper, true), (lower, false)] {
                drawRedZones(&context, pivot, r, half.scale, isUpper)
                drawScale(&context, pivot, r, half.scale, isUpper)
            }
            drawTitles(&context, c, r)
        }
    }

    private func angle(_ scale: SmallGauge.Scale, _ value: Double, _ isUpper: Bool) -> Angle {
        .degrees(Self.angle(scale.fraction(value), upper: isUpper))
    }

    private func drawRedZones(_ context: inout GraphicsContext, _ pivot: CGPoint, _ r: CGFloat, _ scale: SmallGauge.Scale, _ isUpper: Bool) {
        let radius = r * (Self.tickOuter + Self.minorTickInner) / 2
        for zone in scale.redZones {
            var band = Path()
            band.addArc(
                center: pivot, radius: radius,
                startAngle: angle(scale, zone.lowerBound, isUpper), endAngle: angle(scale, zone.upperBound, isUpper),
                clockwise: isUpper
            )
            context.stroke(band, with: .color(look.warning.opacity(0.9)), lineWidth: r * (Self.tickOuter - Self.minorTickInner))
        }
    }

    private func drawScale(_ context: inout GraphicsContext, _ pivot: CGPoint, _ r: CGFloat, _ scale: SmallGauge.Scale, _ isUpper: Bool) {
        let tolerance = scale.step / 100
        for value in stride(from: scale.range.lowerBound, through: scale.range.upperBound + tolerance, by: scale.step) {
            let major = scale.numerals.contains { abs($0 - value) < tolerance }
            let inner = major ? Self.majorTickInner : Self.minorTickInner
            let width = r * (major ? 0.045 : 0.03)
            var bar = context
            bar.translateBy(x: pivot.x, y: pivot.y)
            bar.rotate(by: angle(scale, value, isUpper))
            bar.fill(
                Path(roundedRect: CGRect(x: r * inner, y: -width / 2, width: r * (Self.tickOuter - inner), height: width), cornerRadius: width * 0.2),
                with: .color(look.printing.opacity(major ? 0.95 : 0.85))
            )
        }
        for value in scale.numerals {
            let a = angle(scale, value, isUpper).radians
            context.draw(
                Text("\(Int(value))").font(look.figureFont(r * 0.15)).foregroundStyle(look.printing),
                at: CGPoint(x: pivot.x + r * Self.numeralRadius * cos(a), y: pivot.y + r * Self.numeralRadius * sin(a))
            )
        }
    }

    /// Each half's name right of the pivot, between the two scales.
    private func drawTitles(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        for (half, y) in [(upper, -0.085), (lower, 0.085)] {
            context.draw(
                Text(verbatim: half.title)
                    .font(look.figureFont(r * 0.1))
                    .tracking(r * 0.012)
                    .foregroundStyle(look.printing.opacity(0.9)),
                at: CGPoint(x: c.x + r * 0.6, y: c.y + r * y)
            )
        }
    }
}

#Preview("Running") {
    HStack {
        DualGauge.batteryAndTemperature(volts: 14.1, celsius: 68, unit: .celsius)
        DualGauge.batteryAndTemperature(volts: 12.2, celsius: 30, unit: .fahrenheit)
        DualGauge.batteryAndTemperature(volts: nil, celsius: nil, unit: .celsius)
    }
    .padding()
    .background(Color.black)
}

#Preview("German look") {
    HStack {
        DualGauge.batteryAndTemperature(volts: 14.1, celsius: 68, unit: .celsius)
        DualGauge.batteryAndTemperature(volts: nil, celsius: nil, unit: .fahrenheit)
    }
    .environment(\.dashLook, .german)
    .padding()
    .background(Color.black)
}
