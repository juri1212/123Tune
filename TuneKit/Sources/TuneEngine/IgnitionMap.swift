/// Advance curves, ported from `TuneServer_init`, `CalculateAdvanceByRPM` and
/// `CalculateAdvanceByPressure` in the upstream simulator.
public struct IgnitionMap: Sendable {
    public struct Point: Sendable {
        public var x: Double
        public var degrees: Double

        public init(x: Double, degrees: Double) {
            self.x = x
            self.degrees = degrees
        }
    }

    /// RPM → degrees. First (500) and last (8000) points are fixed on the device.
    public var advanceCurve: [Point] = [
        .init(x: 500, degrees: 0), .init(x: 700, degrees: 0), .init(x: 800, degrees: 0),
        .init(x: 1000, degrees: 4), .init(x: 1500, degrees: 12), .init(x: 1800, degrees: 17),
        .init(x: 3000, degrees: 30), .init(x: 4500, degrees: 33), .init(x: 8000, degrees: 33),
    ]

    /// Manifold pressure (kPa) → extra degrees ("vacuum advance").
    public var mapCurve: [Point] = [
        .init(x: 0, degrees: 11), .init(x: 29, degrees: 11), .init(x: 30, degrees: 11),
        .init(x: 40, degrees: 11), .init(x: 88, degrees: 0), .init(x: 100, degrees: 0),
        .init(x: 200, degrees: 0),
    ]

    /// The MAP curve only applies at or above this RPM.
    public var mapCurveStartRPM = 1200.0
    public var rpmLimit = 4650.0

    public var tuningMode = false
    public var tuningOffset = 0.0

    public init() {}

    public func advance(rpm: Double, manifoldPressure: Double) -> Double {
        var degrees = Self.interpolate(advanceCurve, at: rpm)
        if rpm >= mapCurveStartRPM {
            degrees += Self.interpolate(mapCurve, at: manifoldPressure)
        }
        if tuningMode {
            degrees += tuningOffset
        }
        return max(0, degrees)
    }

    /// Linear interpolation. Below the first point the curve gives 0°, as on the
    /// device; above the last point it holds the last value.
    public static func interpolate(_ curve: [Point], at x: Double) -> Double {
        guard let first = curve.first, x >= first.x else { return 0 }
        for (lower, upper) in zip(curve, curve.dropFirst()) where x <= upper.x {
            let span = upper.x - lower.x
            guard span > 0 else { return lower.degrees }
            return lower.degrees + (x - lower.x) / span * (upper.degrees - lower.degrees)
        }
        return curve.last?.degrees ?? 0
    }
}
