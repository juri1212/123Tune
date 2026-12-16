import Foundation

/// The car's acceleration from the iPhone's motion sensors, in g (9.81 m/s²),
/// over the time since the previous track point (about a second).
///
/// Signs follow the car, not the iPhone: `lateral` is positive toward the
/// right, so in a right-hand bend, and `longitudinal` is positive while
/// speeding up and negative while braking.
public struct GForce: Equatable, Sendable {
    /// The average sideways acceleration, positive toward the right.
    public var lateral: Double
    /// The average acceleration along the car, positive speeding up, negative braking.
    public var longitudinal: Double
    /// The sideways reading furthest from zero, with its sign.
    public var lateralPeak: Double
    /// The reading along the car furthest from zero, with its sign.
    public var longitudinalPeak: Double

    public init(lateral: Double, longitudinal: Double, lateralPeak: Double, longitudinalPeak: Double) {
        self.lateral = lateral
        self.longitudinal = longitudinal
        self.lateralPeak = lateralPeak
        self.longitudinalPeak = longitudinalPeak
    }
}
