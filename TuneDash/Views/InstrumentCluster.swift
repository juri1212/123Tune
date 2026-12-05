import SwiftUI

/// What the playback cockpit shows at one moment of a drive.
struct DashReadings: Equatable {
    /// Nil where the recording has no ignition data: the needle rests on its pin.
    var rpm: Double?
    /// Highest rpm so far, for the rev counter's tell-tale.
    var peakRPM: Double = 0
    /// m/s.
    var speed: Double?
    var voltage: Double?
    /// °C.
    var temperature: Double?
    /// Degrees BTDC.
    var advance: Double?
    /// Meters driven so far.
    var trip: Double = 0
    /// Meters, the whole drive.
    var odometer: Double = 0
    /// Lit like the ignition warning lamp: ignition on, engine not turning.
    var ignitionLamp = false
}

/// The four instruments of an Austin-Healey dash, left to right: the dual battery and
/// temperature gauge where the oil and water gauge sits, the rev counter, the speedometer
/// with its trip meter and odometer, and the advance gauge in the place of the fuel gauge.
///
/// The view places them where it's told: the right-hand large and small instruments'
/// centres, from the top middle of the view; the left-hand ones mirror them.
struct InstrumentCluster: View {
    var readings: DashReadings
    var maxRPM: Double
    var redline: Double
    var dialName: String
    var speedUnit: SpeedUnit
    var temperatureUnit: TemperatureUnit
    /// Diameter of the two large instruments, in points.
    var size: CGFloat
    var large: CGPoint
    var small: CGPoint

    /// Diameter of the small instruments, as a fraction of the large ones'.
    nonisolated static let smallSize: CGFloat = 0.56

    var body: some View {
        GeometryReader { proxy in
            let middle = proxy.size.width / 2
            let smallDiameter = size * Self.smallSize
            ZStack(alignment: .topLeading) {
                instrument(smallDiameter, at: CGPoint(x: middle - small.x, y: small.y)) {
                    DualGauge.batteryAndTemperature(volts: readings.voltage, celsius: readings.temperature, unit: temperatureUnit)
                }
                instrument(size, at: CGPoint(x: middle - large.x, y: large.y)) {
                    RevCounterGauge(
                        rpm: readings.rpm ?? 0, maxRPM: maxRPM, redline: redline,
                        peakRPM: readings.peakRPM, isLive: readings.rpm != nil, dialName: dialName
                    )
                }
                instrument(size, at: CGPoint(x: middle + large.x, y: large.y)) {
                    SpeedometerGauge(
                        speed: readings.speed, unit: speedUnit, trip: readings.trip, odometer: readings.odometer,
                        ignitionLamp: readings.ignitionLamp, dialName: dialName
                    )
                }
                instrument(smallDiameter, at: CGPoint(x: middle + small.x, y: small.y)) {
                    SmallGauge.advance(degrees: readings.advance)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// An instrument set into the dash, throwing a soft shadow down to the right.
    private func instrument(_ diameter: CGFloat, at centre: CGPoint, @ViewBuilder content: () -> some View) -> some View {
        content()
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.75), radius: diameter * 0.04, x: diameter * 0.012, y: diameter * 0.035)
            .position(centre)
    }
}

/// Fine speckle for leather-grain vinyl, the same on every draw.
enum Grain {
    /// Speckles `rect` with one fleck per `spacing` square points.
    static func draw(_ context: inout GraphicsContext, in rect: CGRect, spacing: CGFloat = 14, seed: UInt64 = 0x123) {
        var random = SplitMix(seed: seed)
        let count = Int(rect.width * rect.height / spacing)
        for _ in 0..<count {
            let x = rect.minX + random.unit() * rect.width
            let y = rect.minY + random.unit() * rect.height
            let d = 0.6 + random.unit() * 1.1
            let light = random.unit() > 0.5
            context.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)),
                with: .color(light ? .white.opacity(0.05) : .black.opacity(0.35))
            )
        }
    }
}

/// Small seeded generator, so textures don't shimmer between draws.
struct SplitMix {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func unit() -> CGFloat {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return CGFloat(z >> 11) / CGFloat(1 << 53)
    }
}

#Preview("Cluster") {
    // In a row, the small instruments level with the large ones.
    let size: CGFloat = 110
    InstrumentCluster(
        readings: DashReadings(
            rpm: 3150, peakRPM: 4400, speed: 26, voltage: 14.1, temperature: 52, advance: 31.4,
            trip: 12_340, odometer: 34_020
        ),
        maxRPM: 6000, redline: 5500, dialName: "TUNEDASH", speedUnit: .kilometersPerHour, temperatureUnit: .celsius,
        size: size,
        large: CGPoint(x: size * 0.525, y: size / 2),
        small: CGPoint(x: size * 1.355, y: size / 2)
    )
    .frame(width: size * 3.3, height: size)
    .padding()
    .background(Color(white: 0.05))
}
