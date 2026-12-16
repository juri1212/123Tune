import Foundation

/// Ignores taps that arrive too soon after a button changed what it does.
///
/// The Record button turns into a recording timer, and a tap on that opens
/// the Stop confirmation, whose Stop button sits where Record was. Without a
/// guard, a quick double tap on Record starts a recording and at once asks
/// to stop it, and a third tap stops it. Each accepted tap (and each change
/// from elsewhere, see `arm`) locks the buttons for `interval`.
public struct TapGuard: Equatable, Sendable {
    /// Long enough to swallow a double tap, and a second tap from someone
    /// who didn't see the first one land (about a second later, in the
    /// usability test). Stopping right after starting is rare, and still
    /// goes through the Stop confirmation.
    public static let defaultInterval: TimeInterval = 1.2

    public let interval: TimeInterval
    public private(set) var lockedUntil: Date?

    public init(interval: TimeInterval = Self.defaultInterval) {
        self.interval = interval
    }

    /// True if a tap now should act. An accepted tap locks the guard.
    public mutating func accept(at now: Date) -> Bool {
        if isLocked(at: now) { return false }
        arm(at: now)
        return true
    }

    /// Locks the guard after a change that didn't come from a tap here, such
    /// as a recording stopped elsewhere or a confirmation that appeared.
    public mutating func arm(at now: Date) {
        lockedUntil = now.addingTimeInterval(interval)
    }

    public func isLocked(at now: Date) -> Bool {
        lockedUntil.map { now < $0 } ?? false
    }
}
