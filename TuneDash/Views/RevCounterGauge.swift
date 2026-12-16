import SwiftUI

/// Rev counter in the dashboard's look. British: a 1950s Smiths chronometric instrument,
/// with a polished chrome bezel, a dished charcoal face with squared off-white numerals
/// (×100 r/min), a silver-white centre disc carrying the maker's name and a ladder-hatched
/// danger sector, and a chrome hub cap; a jewel lights at the redline. German: a matt black
/// face in a thin chrome ring, pale green figures, printed green and red bands for the
/// working range and the redline, and two lamps in the centre, green while the engine
/// turns and red over the redline.
///
/// A red tell-tale needle holds the peak (faded while it's only held, with no live data).
/// With no data the needle drops back below zero onto its stop, like an instrument with the
/// ignition off.
struct RevCounterGauge: View {
    var rpm: Double
    var maxRPM: Double
    var redline: Double
    var peakRPM: Double
    var isLive: Bool
    /// True when the peak is from before the engine or link went quiet. It's
    /// drawn faded then, so it can't be mistaken for a reading.
    var isPeakHeld = false
    /// Printed where the maker's name goes; empty for a plain dial.
    var dialName: String = Self.defaultDialName

    static let defaultDialName = "TUNEDASH"
    static let dialNameLimit = 20

    @Environment(\.dashLook) private var look

    private var scale: Chronometric.Scale {
        Chronometric.Scale(maximum: maxRPM, minorStep: 500, majorStep: 1000, numeralDivisor: 100)
    }

    private var overRedline: Bool { isLive && rpm >= redline }
    private var needleDegrees: Double { isLive ? scale.angle(rpm).degrees : Chronometric.restAngle }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let r = size / 2
            ZStack {
                switch look {
                case .british:
                    Dial(scale: scale, redline: redline, dialName: dialName)
                    Chronometric.WarningJewel(color: Vintage.ruby, lit: overRedline, r: r)
                    if peakRPM > 0 { telltale(r, length: 0.7) }
                    Chronometric.Needle(degrees: needleDegrees, r: r)
                    Chronometric.Hub(r: r)
                    Chronometric.Glass(r: r)
                case .german:
                    GermanDial(scale: scale, redline: redline, dialName: dialName)
                    German.Lamp(color: Vintage.lamp, lit: isLive, r: r, x: -0.12, y: -0.21)
                    German.Lamp(color: German.red, lit: overRedline, r: r, x: 0.12, y: -0.21)
                    if peakRPM > 0 { telltale(r, length: 0.8) }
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
        .accessibilityLabel("Rev counter")
        .accessibilityValue(isLive ? "\(Int(rpm)) rpm" : "No data")
    }

    /// Thin red peak-hold needle that stays where the main needle last peaked.
    private func telltale(_ r: CGFloat, length: CGFloat) -> some View {
        NeedleShape(tail: 0, root: 0.01, tip: 0.005, length: length)
            .fill(Vintage.ruby.opacity(isPeakHeld ? 0.3 : 0.9))
            .frame(width: 2 * r, height: 2 * r)
            .shadow(color: .black.opacity(0.5), radius: r * 0.008, x: r * 0.006, y: r * 0.012)
            .rotationEffect(scale.angle(peakRPM))
            .animation(.easeOut(duration: 0.25), value: peakRPM)
            .animation(.easeInOut(duration: 0.6), value: isPeakHeld)
    }
}

/// Static instrument: bezel, face, ticks, numerals, stop pin, centre disc and printing.
private struct Dial: View {
    let scale: Chronometric.Scale
    let redline: Double
    let dialName: String

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)

            // Wide chrome bezel over a deep flange, then the dished face of the Smiths original.
            InstrumentCase.drawBezel(&context, center: c, radius: r, faceRadius: Chronometric.faceRadius, bezelInner: Chronometric.bezelInner)
            Chronometric.drawFace(&context, c, r)
            Chronometric.drawScale(&context, c, r, scale)
            Chronometric.drawStopPin(&context, c, r)
            Chronometric.drawDisc(&context, c, r, light: Vintage.discLight, shade: Vintage.discShade)
            drawDangerSector(&context, c, r)
            Chronometric.drawDiscScrews(&context, c, r)
            Chronometric.drawMakerName(&context, c, r, dialName)
            drawPrinting(&context, c, r)
            Chronometric.drawJewelLabel(&context, c, r, "SHIFT")
        }
    }

    /// Ladder-hatched danger sector on the disc, from the redline to the end of the scale.
    private func drawDangerSector(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        guard redline < scale.maximum else { return }
        let inner = r * 0.175
        let outer = r * 0.335
        let from = scale.angle(redline)
        let to = scale.angle(scale.maximum)
        var sector = Path()
        sector.addArc(center: c, radius: outer, startAngle: from, endAngle: to, clockwise: false)
        sector.addArc(center: c, radius: inner, startAngle: to, endAngle: from, clockwise: true)
        sector.closeSubpath()

        let rungs = 10
        var ladder = Path()
        for step in 1..<rungs {
            let radius = inner + (outer - inner) * CGFloat(step) / CGFloat(rungs)
            ladder.move(to: Chronometric.point(c, radius, from.radians))
            ladder.addArc(center: c, radius: radius, startAngle: from, endAngle: to, clockwise: false)
        }
        let ink = Color(white: 0.12)
        // Round joins: the move lands a hair off the arc start, and a miter there spikes.
        context.stroke(ladder, with: .color(ink), style: StrokeStyle(lineWidth: max(0.6, r * 0.0055), lineJoin: .round))
        context.stroke(sector, with: .color(ink), style: StrokeStyle(lineWidth: max(0.8, r * 0.007), lineJoin: .round))
    }

    private func drawPrinting(_ context: inout GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
        context.draw(
            Text(verbatim: "RPM")
                .font(Vintage.dialFont(r * 0.106))
                .tracking(r * 0.014)
                .foregroundStyle(Chronometric.ink),
            at: CGPoint(x: c.x + r * 0.007, y: c.y + r * 0.296)
        )
        context.draw(
            Text(verbatim: "X100")
                .font(Vintage.dialFont(r * 0.058, light: true))
                .tracking(r * 0.004)
                .foregroundStyle(Chronometric.ink),
            at: CGPoint(x: c.x, y: c.y + r * 0.37)
        )
    }
}

/// The German look's static instrument: ring, face, scale, bands, centre ring and printing.
private struct GermanDial: View {
    let scale: Chronometric.Scale
    let redline: Double
    let dialName: String

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            German.drawCase(&context, c, r)
            // The working range from about half the redline, then the redline's own band.
            let top = min(redline, scale.maximum)
            German.drawBand(&context, c, r, scale, from: (top * 0.5 / 500).rounded() * 500, to: top, color: German.green)
            German.drawBand(&context, c, r, scale, from: top, to: min(scale.maximum, top + scale.maximum / 10), color: German.red, solid: true)
            German.drawScale(&context, c, r, scale)
            German.drawRing(&context, c, r)
            German.drawDialName(&context, c, r, dialName, y: 0.24, width: 0.52)
            German.drawLegend(&context, c, r, ["RPM", "×100"], y: 0.6)
        }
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

#Preview("Engine off, peak held") {
    RevCounterGauge(rpm: 0, maxRPM: 8000, redline: 5500, peakRPM: 4400, isLive: false, isPeakHeld: true)
        .padding()
        .background(Color.black)
}

#Preview("12000 scale, long name") {
    RevCounterGauge(rpm: 7400, maxRPM: 12000, redline: 9500, peakRPM: 8200, isLive: true, dialName: "VINTAGE MOTOR WORKS")
        .padding()
        .background(Color.black)
}

#Preview("German look") {
    HStack {
        RevCounterGauge(rpm: 3250, maxRPM: 6000, redline: 4500, peakRPM: 4400, isLive: true)
        RevCounterGauge(rpm: 5600, maxRPM: 8000, redline: 5500, peakRPM: 5700, isLive: true, dialName: "VINTAGE MOTOR WORKS")
        RevCounterGauge(rpm: 0, maxRPM: 12000, redline: 9500, peakRPM: 4400, isLive: false, isPeakHeld: true)
    }
    .environment(\.dashLook, .german)
    .padding()
    .background(Color.black)
}
