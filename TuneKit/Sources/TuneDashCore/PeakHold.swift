import Foundation

/// The rev counter's peak-hold tell-tale: the highest rpm of the current drive.
///
/// A peak must never pass for a live reading. While no live rpm arrives
/// (engine or ignition off, or the link dropped and is reconnecting) the
/// peak is only *held*, which the dashboard shows faded. If the engine comes
/// back within `expiry`, such as after a stall at a junction or a short
/// Bluetooth drop, the drive goes on with its peak. After a longer quiet
/// spell, or when the app comes back the next day, it's cleared, so a new
/// drive starts from zero. A new connection clears it at once (`reset`).
public struct PeakHold: Equatable, Sendable {
    /// How long a peak is kept without live data before the drive counts as over.
    public static let defaultExpiry: TimeInterval = 60

    /// The peak rpm, 0 for none.
    public private(set) var rpm = 0.0
    /// When the last live rpm arrived.
    public private(set) var lastLiveAt: Date?
    public let expiry: TimeInterval

    public init(expiry: TimeInterval = Self.defaultExpiry) {
        self.expiry = expiry
    }

    /// True when there's a peak to show.
    public var hasPeak: Bool { rpm > 0 }

    /// Notes a live rpm reading.
    public mutating func record(_ rpm: Double, at now: Date) {
        lastLiveAt = now
        if rpm > self.rpm { self.rpm = rpm }
    }

    /// Clears a peak that has gone without live data for longer than
    /// `expiry`. Call it regularly, such as once a second and when the app
    /// comes back to the foreground. Returns true if the peak was cleared.
    @discardableResult
    public mutating func expire(at now: Date) -> Bool {
        guard hasPeak, let lastLiveAt, now.timeIntervalSince(lastLiveAt) > expiry else { return false }
        reset()
        return true
    }

    /// Starts over from zero: a new connection, or the user tapped reset.
    public mutating func reset() {
        rpm = 0
        lastLiveAt = nil
    }

    /// Starts over from the current rpm, as when the user resets the peak
    /// while driving. Without live data it's the same as `reset`.
    public mutating func reset(toLive rpm: Double?, at now: Date) {
        reset()
        if let rpm, rpm > 0 { record(rpm, at: now) }
    }
}
