import SwiftUI

/// What the playback dashboard shows at one moment of a drive.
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

/// The instrument panel of an Austin-Healey, padded black vinyl with four chrome-ringed
/// instruments: the dual battery and temperature gauge where the oil and water gauge sits,
/// the rev counter, the speedometer with its trip meter and odometer, and the advance
/// gauge in the place of the fuel gauge.
struct HealeyDashboard: View {
    var readings: DashReadings
    var maxRPM: Double
    var redline: Double
    var dialName: String
    var speedUnit: SpeedUnit
    var temperatureUnit: TemperatureUnit
    /// Printed faintly along the panel's lower edge, such as a note that the drive has no
    /// ignition data.
    var plate: String?

    /// Sizes as fractions of a large instrument's diameter.
    private static let smallSize: CGFloat = 0.56
    private static let gap: CGFloat = 0.05
    private static let inset: CGFloat = 0.11
    private static let rim: CGFloat = 0.1
    private static let width: CGFloat = 2 + 2 * smallSize + 3 * gap + 2 * inset
    private static let height: CGFloat = 1 + 2 * rim

    var body: some View {
        GeometryReader { proxy in
            let big = proxy.size.width / Self.width
            let small = big * Self.smallSize
            HStack(spacing: big * Self.gap) {
                instrument(small) {
                    DualGauge.batteryAndTemperature(volts: readings.voltage, celsius: readings.temperature, unit: temperatureUnit)
                }
                instrument(big) {
                    RevCounterGauge(
                        rpm: readings.rpm ?? 0, maxRPM: maxRPM, redline: redline,
                        peakRPM: readings.peakRPM, isLive: readings.rpm != nil, dialName: dialName
                    )
                }
                instrument(big) {
                    SpeedometerGauge(
                        speed: readings.speed, unit: speedUnit, trip: readings.trip, odometer: readings.odometer,
                        ignitionLamp: readings.ignitionLamp, dialName: dialName
                    )
                }
                instrument(small) {
                    SmallGauge.advance(degrees: readings.advance)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(VinylPanel())
            .overlay(alignment: .bottom) {
                if let plate {
                    Text(plate)
                        .font(Vintage.font(big * 0.075))
                        .tracking(big * 0.012)
                        .foregroundStyle(Vintage.ivory.opacity(0.45))
                        .padding(.bottom, big * 0.025)
                }
            }
        }
        .aspectRatio(Self.width / Self.height, contentMode: .fit)
        .accessibilityElement(children: .contain)
    }

    /// An instrument set into the vinyl, throwing a soft shadow down to the right.
    private func instrument(_ size: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        content()
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.7), radius: size * 0.04, x: size * 0.012, y: size * 0.035)
    }
}

/// The padded dash panel: black leather-grain vinyl, rolled at the edges.
private struct VinylPanel: View {
    var body: some View {
        GeometryReader { proxy in
            let shape = RoundedRectangle(cornerRadius: proxy.size.height * 0.3, style: .continuous)
            shape
                .fill(LinearGradient(
                    colors: [Color(white: 0.16), Color(white: 0.085), Color(white: 0.05)],
                    startPoint: .top, endPoint: .bottom
                ))
                .overlay(Grain().clipShape(shape))
                // Rolled top edge catching the light, the underside in shadow.
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.22), .white.opacity(0.04), .black.opacity(0.6)],
                            startPoint: .top, endPoint: .bottom
                        ),
                        lineWidth: max(1.5, proxy.size.height * 0.025)
                    )
                )
                .shadow(color: .black.opacity(0.8), radius: 6, y: 4)
        }
    }
}

/// Fine speckle for the leather grain, the same on every draw.
private struct Grain: View {
    var body: some View {
        Canvas { context, size in
            var random = SplitMix(seed: 0x123)
            let count = Int(size.width * size.height / 14)
            for _ in 0..<count {
                let x = random.unit() * size.width
                let y = random.unit() * size.height
                let d = 0.6 + random.unit() * 1.1
                let light = random.unit() > 0.5
                context.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)),
                    with: .color(light ? .white.opacity(0.05) : .black.opacity(0.35))
                )
            }
        }
        .allowsHitTesting(false)
    }
}

/// Small seeded generator, so the grain doesn't shimmer between draws.
private struct SplitMix {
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

#Preview("Cruising") {
    HealeyDashboard(
        readings: DashReadings(
            rpm: 3150, peakRPM: 4400, speed: 26, voltage: 14.1, temperature: 52, advance: 31.4,
            trip: 12_340, odometer: 34_020
        ),
        maxRPM: 6000, redline: 5500, dialName: "TUNEDASH", speedUnit: .kilometersPerHour, temperatureUnit: .celsius
    )
    .padding()
    .background(Color(white: 0.05))
}

#Preview("No ignition data") {
    HealeyDashboard(
        readings: DashReadings(speed: 13, trip: 800, odometer: 5_000),
        maxRPM: 6000, redline: 5500, dialName: "TUNEDASH", speedUnit: .milesPerHour, temperatureUnit: .fahrenheit,
        plate: "NO IGNITION DATA"
    )
    .padding()
    .background(Color(white: 0.05))
}
