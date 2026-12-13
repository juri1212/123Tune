import Foundation

/// Something the dashboard can show. A `DashLayout` lists the ones shown, in order.
public enum DashElement: String, CaseIterable, Codable, Sendable, Identifiable {
    /// The large rev counter.
    case revCounter
    /// The rpm in figures and the peak; the Connect button until a unit is chosen.
    case rpmReadout
    /// GPS speed on a dial, with the running recording's distance on its trip meter.
    case speedometer
    /// The car's g-forces from the motion sensors: a ball on a friction circle and the
    /// strongest each way.
    case gForce
    case temperature
    case battery
    case advance
    /// GPS speed in figures and the Record button.
    case driveTile

    public var id: Self { self }

    /// Round instruments come in three sizes; the readout and the drive tile take a row
    /// of their own.
    public var isGauge: Bool {
        switch self {
        case .rpmReadout, .driveTile: false
        default: true
        }
    }

    /// The drive tile holds Record, so it can move but not go.
    public var isRemovable: Bool { self != .driveTile }

    /// The size it comes in when added.
    public var defaultSize: DashSize {
        switch self {
        case .revCounter: .large
        case .speedometer, .gForce: .medium
        default: .small
        }
    }
}

/// How much of a row a gauge takes.
public enum DashSize: String, CaseIterable, Codable, Sendable, Comparable {
    case small
    case medium
    case large

    /// Share of the row's width: three small gauges fill a row, two medium ones or one large.
    public var share: Double {
        switch self {
        case .small: 1.0 / 3
        case .medium: 0.5
        case .large: 1
        }
    }

    /// One size up, from large back to small, so one button steps through them all.
    public var next: DashSize {
        larger ?? .small
    }

    public var larger: DashSize? {
        switch self {
        case .small: .medium
        case .medium: .large
        case .large: nil
        }
    }

    public var smaller: DashSize? {
        switch self {
        case .small: nil
        case .medium: .small
        case .large: .medium
        }
    }

    public static func < (lhs: DashSize, rhs: DashSize) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// One element on the dashboard and its size.
public struct DashItem: Equatable, Hashable, Sendable, Identifiable {
    public var element: DashElement
    /// Only gauges have a size; the others always span a row and keep `.large`.
    public var size: DashSize

    public var id: DashElement { element }

    public init(_ element: DashElement, _ size: DashSize? = nil) {
        self.element = element
        self.size = element.isGauge ? size ?? element.defaultSize : .large
    }
}

/// What the dashboard shows, top to bottom and left to right, and how large. Every
/// element appears at most once, and the drive tile always does.
public struct DashLayout: Equatable, Sendable {
    public private(set) var items: [DashItem]

    public init(_ items: [DashItem]) {
        self.items = Self.normalized(items)
    }

    /// UserDefaults key.
    public static let storageKey = "dashboard.layout"

    /// The rev counter across the screen with the rpm in figures below it, then the
    /// temperature, battery and advance gauges, and the drive tile.
    public static let standard = DashLayout([
        DashItem(.revCounter, .large),
        DashItem(.rpmReadout),
        DashItem(.temperature, .small),
        DashItem(.battery, .small),
        DashItem(.advance, .small),
        DashItem(.driveTile),
    ])

    /// The rev counter and a speedometer side by side, as on many period dashboards.
    public static let twinDials = DashLayout([
        DashItem(.revCounter, .medium),
        DashItem(.speedometer, .medium),
        DashItem(.rpmReadout),
        DashItem(.temperature, .small),
        DashItem(.battery, .small),
        DashItem(.advance, .small),
        DashItem(.driveTile),
    ])

    /// The elements that aren't shown, in their usual order.
    public var hidden: [DashElement] {
        DashElement.allCases.filter { !contains($0) }
    }

    public func contains(_ element: DashElement) -> Bool {
        index(of: element) != nil
    }

    public func index(of element: DashElement) -> Int? {
        items.firstIndex { $0.element == element }
    }

    public func size(of element: DashElement) -> DashSize? {
        items.first { $0.element == element }?.size
    }

    /// Moves `element` to `index`, counted in the list without it, so the element ends up
    /// at that index.
    public mutating func move(_ element: DashElement, to index: Int) {
        guard let from = self.index(of: element) else { return }
        let item = items.remove(at: from)
        items.insert(item, at: min(max(index, 0), items.count))
    }

    /// Moves `element` `offset` places on: negative for earlier.
    public mutating func move(_ element: DashElement, by offset: Int) {
        guard let from = index(of: element) else { return }
        move(element, to: from + offset)
    }

    /// Ignored for the readout and the drive tile, which have no size.
    public mutating func setSize(_ size: DashSize, of element: DashElement) {
        guard element.isGauge, let at = index(of: element) else { return }
        items[at].size = size
    }

    /// Ignored for the drive tile.
    public mutating func remove(_ element: DashElement) {
        guard element.isRemovable else { return }
        items.removeAll { $0.element == element }
    }

    /// Adds `element` in its default size where it's likely wanted: the readout under the
    /// rev counter, a gauge after the last gauge.
    public mutating func add(_ element: DashElement) {
        guard !contains(element) else { return }
        let at: Int
        if element == .rpmReadout, let revCounter = index(of: .revCounter) {
            at = revCounter + 1
        } else if let lastGauge = items.lastIndex(where: { $0.element.isGauge }) {
            at = lastGauge + 1
        } else {
            at = 0
        }
        items.insert(DashItem(element), at: at)
    }

    /// The first of each element, and the drive tile at the end if it was missing.
    private static func normalized(_ items: [DashItem]) -> [DashItem] {
        var seen = Set<DashElement>()
        var result = items
            .filter { seen.insert($0.element).inserted }
            .map { DashItem($0.element, $0.size) }
        if !seen.contains(.driveTile) { result.append(DashItem(.driveTile)) }
        return result
    }
}

/// Stored as JSON. Elements from a later version are skipped.
extension DashLayout: RawRepresentable {
    private struct Stored: Codable {
        struct Item: Codable {
            var element: String
            var size: String?
        }

        var version: Int
        var items: [Item]
    }

    public init?(rawValue: String) {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: Data(rawValue.utf8)) else { return nil }
        self.init(stored.items.compactMap { item in
            DashElement(rawValue: item.element).map { DashItem($0, item.size.flatMap(DashSize.init(rawValue:))) }
        })
    }

    public var rawValue: String {
        let stored = Stored(version: 1, items: items.map {
            .init(element: $0.element.rawValue, size: $0.element.isGauge ? $0.size.rawValue : nil)
        })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(stored)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
