import SwiftUI

/// Speedometer in the dashboard's look. British: the Smiths instrument next to the rev
/// counter on an Austin-Healey dash, with the same chronometric case and numerals, a grey
/// centre disc with the trip meter above the hub and the odometer below it, and a red
/// IGNITION lamp. German: green figures on black like the rev counter, white drums for the
/// odometer above the hub and the trip below it, the lamp in the gap under the scale.
///
/// The counters' drums roll from one digit to the next, as on the real thing. Without an
/// odometer reading only the trip meter shows, above the hub. With no speed the needle
/// rests on its stop.
struct SpeedometerGauge: View {
    /// Meters per second; nil when unknown.
    var speed: Double?
    var unit: SpeedUnit
    /// Meters, shown on the trip meter in tenths of the unit.
    var trip: Double
    /// Meters, shown on the odometer in tenths of the unit; nil for no odometer.
    var odometer: Double?
    var ignitionLamp: Bool
    /// Printed where the maker's name goes; empty for a plain dial.
    var dialName: String = RevCounterGauge.defaultDialName

    @Environment(\.dashLook) private var look

    private var scale: Chronometric.Scale {
        switch unit {
        case .kilometersPerHour: Chronometric.Scale(maximum: 200, minorStep: 10, majorStep: 20)
        case .milesPerHour: Chronometric.Scale(maximum: 120, minorStep: 10, majorStep: 20)
        }
    }

    private var needleDegrees: Double {
        speed.map { scale.angle(unit.speed(metersPerSecond: $0)).degrees } ?? Chronometric.restAngle
    }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let r = size / 2
            let counters = Counters.Placement(look: look, hasOdometer: odometer != nil)
            ZStack {
                switch look {
                case .british:
                    SpeedometerDial(scale: scale, unitLabel: unit.dialLabel, dialName: dialName, counters: counters)
                    Counters(trip: unit.tenths(meters: trip), odometer: odometer.map(unit.tenths(meters:)), placement: counters)
                    Chronometric.WarningJewel(color: Vintage.ruby, lit: ignitionLamp, r: r)
                    Chronometric.Needle(degrees: needleDegrees, r: r)
                    Chronometric.Hub(r: r)
                    Chronometric.Glass(r: r)
                case .german:
                    GermanSpeedometerDial(scale: scale, unitLabel: unit.dialLabel, dialName: dialName, counters: counters)
                    Counters(trip: unit.tenths(meters: trip), odometer: odometer.map(unit.tenths(meters:)), placement: counters)
                    German.Lamp(color: German.red, lit: ignitionLamp, r: r, x: 0, y: 0.5)
                    German.Needle(degrees: needleDegrees, r: r)
                    German.Hub(r: r)
                    German.Glass(r: r)
                }
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speedometer")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        let reading = speed.map { String(format: "%.0f ", unit.speed(metersPerSecond: $0)) + unit.symbol } ?? "No speed"
        return "\(reading), trip \(unit.distance(meters: trip))"
    }
}

/// Static instrument: bezel, face, scale, stop pin, grey disc and its printing.
private struct SpeedometerDial: View {
    let scale: Chronometric.Scale
    let unitLabel: String
    let dialName: String
    let counters: Counters.Placement

    static let discLight = Color(red: 0.8, green: 0.8, blue: 0.78)
    static let discShade = Color(red: 0.62, green: 0.62, blue: 0.6)

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)

            InstrumentCase.drawBezel(&context, center: c, radius: r, faceRadius: Chronometric.faceRadius, bezelInner: Chronometric.bezelInner)
            Chronometric.drawFace(&context, c, r)
            Chronometric.drawScale(&context, c, r, scale)
            Chronometric.drawStopPin(&context, c, r)
            Chronometric.drawDisc(&context, c, r, light: Self.discLight, shade: Self.discShade)
            Chronometric.drawDiscScrews(&context, c, r)
            Chronometric.drawMakerName(&context, c, r, dialName)
            counters.drawWindows(&context, c, r)
            context.draw(
                Text(verbatim: unitLabel)
                    .font(Vintage.dialFont(r * 0.075))
                    .tracking(r * 0.012)
                    .foregroundStyle(Chronometric.ink),
                at: CGPoint(x: c.x + r * 0.005, y: c.y + r * 0.335)
            )
            Chronometric.drawJewelLabel(&context, c, r, "IGNITION")
        }
    }
}

/// The German look's static instrument: ring, face, scale, centre ring, counter windows
/// and printing.
private struct GermanSpeedometerDial: View {
    let scale: Chronometric.Scale
    let unitLabel: String
    let dialName: String
    let counters: Counters.Placement

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            German.drawCase(&context, c, r)
            German.drawScale(&context, c, r, scale)
            German.drawRing(&context, c, r)
            counters.drawWindows(&context, c, r)
            German.drawLegend(&context, c, r, [unitLabel], y: 0.64)
            German.drawDialName(&context, c, r, dialName, y: 0.75, width: 0.4)
        }
    }
}

/// The trip meter and the odometer behind small windows in the dial, the last drum of each
/// counting tenths in another colour. British: white figures on black drums, the trip
/// above the hub. German: black figures on white drums, the odometer above the hub and the
/// trip below.
private struct Counters: View {
    /// Tenths of the unit.
    var trip: Double
    var odometer: Double?
    var placement: Placement

    /// Where the windows go and how the drums look.
    struct Placement {
        var look: DashLook
        var hasOdometer: Bool

        var tripY: CGFloat {
            look == .german && hasOdometer ? 0.2 : -0.235 * scaleY
        }

        var odometerY: CGFloat {
            look == .german ? -0.2 : 0.235
        }

        /// The German centre is smaller; its windows sit a little closer to the hub.
        private var scaleY: CGFloat { look == .german ? 0.85 : 1 }

        var drum: Color { look == .german ? Color(white: 0.9) : Color(white: 0.06) }
        var ink: Color { look == .german ? Color(white: 0.08) : Vintage.dialWhite }
        var tripTenths: Color { look == .german ? German.red : Vintage.amber }
        var tripTenthsInk: Color { look == .german ? German.needle : Color(white: 0.08) }
        var odometerTenths: Color { look == .german ? German.red : Vintage.dialWhite }
        var odometerTenthsInk: Color { look == .german ? German.needle : Color(white: 0.08) }

        func drawWindows(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
            Counters.drawWindow(&context, c, r, drums: Counters.tripDrums, centerY: tripY)
            if hasOdometer {
                Counters.drawWindow(&context, c, r, drums: Counters.odometerDrums, centerY: odometerY)
            }
        }
    }

    static let tripDrums = 4
    static let odometerDrums = 6
    static let drumWidth: CGFloat = 0.066
    static let drumHeight: CGFloat = 0.092
    static let drumGap: CGFloat = 0.006
    static let frame: CGFloat = 0.012

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let p = placement
            Self.drawDrums(&context, c, r, value: trip, drums: Self.tripDrums, centerY: p.tripY,
                           drum: p.drum, ink: p.ink, tenthsDrum: p.tripTenths, tenthsInk: p.tripTenthsInk)
            if let odometer {
                Self.drawDrums(&context, c, r, value: odometer, drums: Self.odometerDrums, centerY: p.odometerY,
                               drum: p.drum, ink: p.ink, tenthsDrum: p.odometerTenths, tenthsInk: p.odometerTenthsInk)
            }
        }
        .allowsHitTesting(false)
    }

    private static func windowRect(_ c: CGPoint, _ r: CGFloat, drums: Int, centerY: CGFloat) -> CGRect {
        let width = CGFloat(drums) * drumWidth + CGFloat(drums - 1) * drumGap
        return CGRect(x: c.x - r * width / 2, y: c.y + r * (centerY - drumHeight / 2), width: r * width, height: r * drumHeight)
    }

    /// The black recess round the drums, drawn with the static dial.
    static func drawWindow(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat, drums: Int, centerY: CGFloat) {
        let rect = windowRect(c, r, drums: drums, centerY: centerY).insetBy(dx: -r * frame, dy: -r * frame)
        let window = Path(roundedRect: rect, cornerRadius: r * 0.012)
        context.fill(window, with: .color(Color(white: 0.04)))
        // A lip of the disc catching the light along the bottom edge.
        context.stroke(window, with: .linearGradient(
            Gradient(colors: [.black.opacity(0.6), .white.opacity(0.45)]),
            startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)
        ), lineWidth: max(0.5, r * 0.006))
    }

    /// `value` in tenths; the rightmost drum shows tenths. A drum turns on to its next
    /// figure while every drum to its right passes from 9 to 0.
    static func drawDrums(
        _ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat,
        value: Double, drums: Int, centerY: CGFloat, drum drumColor: Color, ink figureInk: Color,
        tenthsDrum: Color, tenthsInk: Color
    ) {
        let window = windowRect(c, r, drums: drums, centerY: centerY)
        let wrap = pow(10, Double(drums))
        let x = max(0, value).truncatingRemainder(dividingBy: wrap)
        let font = Vintage.dialFont(r * drumHeight * 0.8)
        let pitch = r * drumHeight * 0.95

        for drum in 0..<drums {
            // Drum 0 is the leftmost; `place` counts from the right, tenths first.
            let place = drums - 1 - drum
            let unit = pow(10, Double(place))
            let below = x.truncatingRemainder(dividingBy: unit)
            let carry = place == 0 ? below : min(max(below - (unit - 1), 0), 1)
            let position = (x / unit).rounded(.down).truncatingRemainder(dividingBy: 10) + (place == 0 ? x.truncatingRemainder(dividingBy: 1) : carry)
            let figure = Int(position.rounded(.down)) % 10
            let turn = CGFloat(position - position.rounded(.down))

            let rect = CGRect(
                x: window.minX + CGFloat(drum) * r * (drumWidth + drumGap), y: window.minY,
                width: r * drumWidth, height: window.height
            )
            let isTenths = place == 0
            var cell = context
            cell.clip(to: Path(rect))
            cell.fill(Path(rect), with: .color(isTenths ? tenthsDrum : drumColor))
            let ink = isTenths ? tenthsInk : figureInk
            for (offset, digit) in [(0, figure), (1, (figure + 1) % 10)] {
                let y = rect.midY + (CGFloat(offset) - turn) * pitch
                cell.draw(Text(verbatim: "\(digit)").font(font).foregroundStyle(ink), at: CGPoint(x: rect.midX, y: y))
            }
            // Shade the drum's curve top and bottom.
            cell.fill(Path(rect), with: .linearGradient(
                Gradient(stops: [
                    .init(color: .black.opacity(0.75), location: 0),
                    .init(color: .clear, location: 0.35),
                    .init(color: .clear, location: 0.65),
                    .init(color: .black.opacity(0.75), location: 1),
                ]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            ))
        }
    }
}

extension SpeedUnit {
    /// As printed under the odometer.
    var dialLabel: String {
        switch self {
        case .kilometersPerHour: "KM/H"
        case .milesPerHour: "MPH"
        }
    }

    /// Tenths of a kilometre or a mile, for the counters.
    func tenths(meters: Double) -> Double {
        switch self {
        case .kilometersPerHour: meters / 100
        case .milesPerHour: meters / 160.9344
        }
    }
}

#Preview("Cruising, km/h") {
    SpeedometerGauge(speed: 24.5, unit: .kilometersPerHour, trip: 12_349, odometer: 34_020, ignitionLamp: false)
        .padding()
        .background(Color.black)
}

#Preview("Stopped, mph, lamp lit") {
    SpeedometerGauge(speed: nil, unit: .milesPerHour, trip: 1_609.344 * 10.25, odometer: 1_609.344 * 28_513.37, ignitionLamp: true, dialName: "")
        .padding()
        .background(Color.black)
}

#Preview("German, both counters and trip only") {
    HStack {
        SpeedometerGauge(speed: 24.5, unit: .kilometersPerHour, trip: 12_349, odometer: 34_020, ignitionLamp: false)
        SpeedometerGauge(speed: nil, unit: .milesPerHour, trip: 5_230, odometer: nil, ignitionLamp: true)
    }
    .environment(\.dashLook, .german)
    .padding()
    .background(Color.black)
}

#Preview("British, trip only") {
    SpeedometerGauge(speed: 13.9, unit: .kilometersPerHour, trip: 5_230, odometer: nil, ignitionLamp: false)
        .padding()
        .background(Color.black)
}
