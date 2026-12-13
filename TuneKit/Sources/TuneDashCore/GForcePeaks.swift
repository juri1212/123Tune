import Foundation

/// The car's g-forces at one moment, for the live G-force gauge. Signs as in
/// `GForce`: `lateral` positive toward the right, `longitudinal` positive
/// while speeding up.
public struct GReading: Equatable, Sendable {
    public var lateral: Double
    public var longitudinal: Double

    public init(lateral: Double, longitudinal: Double) {
        self.lateral = lateral
        self.longitudinal = longitudinal
    }

    public static let zero = GReading(lateral: 0, longitudinal: 0)

    /// The combined g-force, whichever way it points.
    public var magnitude: Double {
        (lateral * lateral + longitudinal * longitudinal).squareRoot()
    }
}

/// The strongest g-force seen each way since the last reset, as the G-force
/// gauge shows them: to the left, to the right, speeding up and braking. All
/// four are positive.
public struct GForcePeaks: Equatable, Sendable {
    public private(set) var left = 0.0
    public private(set) var right = 0.0
    public private(set) var accelerating = 0.0
    public private(set) var braking = 0.0

    public init() {}

    public var isEmpty: Bool { self == GForcePeaks() }

    public mutating func record(_ g: GReading) {
        right = max(right, g.lateral)
        left = max(left, -g.lateral)
        accelerating = max(accelerating, g.longitudinal)
        braking = max(braking, -g.longitudinal)
    }

    public mutating func reset() {
        self = GForcePeaks()
    }
}
