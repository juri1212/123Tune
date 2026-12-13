import CoreGraphics
import Foundation

/// Where the dashboard's elements go on the screen.
///
/// Gauges fill rows left to right, each taking its size's share of the row's width (three
/// small, two medium or one large) and as tall as it's wide; the rpm readout and the drive
/// tile take a row of their own. A row that isn't full is centred. When everything is too
/// tall for the screen, all gauges in the column shrink by the same factor, so they keep
/// their sizes relative to each other.
///
/// Upright, the header runs across the top and the elements form one column below it,
/// centred in the room that's left. On its side the screen has two columns: the first
/// elements on the left, the rest under the header on the right, split where the gauges
/// come out largest. With the standard layout, that's the rev counter on the left and the
/// rest on the right.
public enum DashArrangement {
    /// What an element needs: a gauge of a size, or a row of its own as tall as it measures.
    public enum Slot: Equatable, Sendable {
        case gauge(DashSize)
        case row
    }

    /// Where the header and each element go, in the order of the slots.
    public struct Frames: Equatable, Sendable {
        public var header: CGRect
        public var items: [CGRect]
        /// Elements on the left in a sideways arrangement; zero when upright.
        public var split: Int
    }

    /// Gauges shrink no further than this. Below it the column runs past the bottom.
    public static let minimumScale = 0.25

    /// Slot indices of each row, top to bottom.
    public static func rows(_ slots: [Slot]) -> [Range<Int>] {
        var rows: [Range<Int>] = []
        var start = 0
        var filled = 0.0
        for (index, slot) in slots.enumerated() {
            switch slot {
            case .row:
                if start < index { rows.append(start..<index) }
                rows.append(index..<index + 1)
                start = index + 1
                filled = 0
            case .gauge(let size):
                if start < index, filled + size.share > 1 + 1e-9 {
                    rows.append(start..<index)
                    start = index
                    filled = 0
                }
                filled += size.share
            }
        }
        if start < slots.count { rows.append(start..<slots.count) }
        return rows
    }

    /// Header across the top, one column below, no wider than `maxWidth`.
    ///
    /// - Parameters:
    ///   - header: The header's height at a width.
    ///   - rowHeight: The height of the row-slot at an index, at a width.
    public static func upright(
        _ slots: [Slot], in size: CGSize, spacing: Double, maxWidth: Double,
        header: (Double) -> Double, rowHeight: (Int, Double) -> Double
    ) -> Frames {
        let width = Double(size.width), height = Double(size.height)
        let headerHeight = header(width)
        let top = headerHeight + spacing
        let columnWidth = min(width, maxWidth)
        let column = Column(slots, indices: Array(slots.indices), width: columnWidth, height: height - top, spacing: spacing, rowHeight: rowHeight)
        let origin = CGPoint(x: (width - columnWidth) / 2, y: top + max(0, (height - top - column.height) / 2))
        return Frames(
            header: CGRect(x: 0, y: 0, width: width, height: headerHeight),
            items: column.frames.map { $0.offsetBy(dx: origin.x, dy: origin.y) },
            split: 0
        )
    }

    /// Two columns: the first elements on the left, the header and the rest on the right.
    public static func sideways(
        _ slots: [Slot], in size: CGSize, spacing: Double,
        header: (Double) -> Double, rowHeight: (Int, Double) -> Double
    ) -> Frames {
        let width = Double(size.width), height = Double(size.height)
        guard slots.count > 1, slots.contains(where: { $0 != .row }) else {
            return upright(slots, in: size, spacing: spacing, maxWidth: 480, header: header, rowHeight: rowHeight)
        }

        struct Candidate {
            var split: Int
            var leftWidth: Double
            var rightWidth: Double
            var left: Column
            var right: Column
            var headerHeight: Double

            /// Everything on screen first, then the most gauge.
            var score: Double {
                (left.fits && right.fits ? 0 : -1e12) + left.area + right.area
            }
        }

        func candidate(_ split: Int, leftWidth: Double, rightWidth: Double) -> Candidate {
            let headerHeight = header(rightWidth)
            let left = Column(Array(slots[..<split]), indices: Array(0..<split), width: leftWidth, height: height, spacing: spacing, rowHeight: rowHeight)
            let right = Column(
                Array(slots[split...]), indices: Array(split..<slots.count),
                width: rightWidth, height: height - headerHeight - spacing, spacing: spacing, rowHeight: rowHeight
            )
            return Candidate(split: split, leftWidth: leftWidth, rightWidth: rightWidth, left: left, right: right, headerHeight: headerHeight)
        }

        // The right column is wide enough for the drive tile and the header's buttons.
        let rightWidth = min(max(width * 0.42, 300), 420, width * 0.6)
        let leftWidth = width - rightWidth - spacing
        var best = (1..<slots.count)
            .map { candidate($0, leftWidth: leftWidth, rightWidth: rightWidth) }
            .max { $0.score < $1.score }!
        // Gauges on the left that the height holds back leave room the right can use.
        let usedLeft = best.left.width
        if usedLeft < best.leftWidth - 1 {
            let widerRight = min(width - usedLeft - spacing, width * 0.6)
            let other = candidate(best.split, leftWidth: width - widerRight - spacing, rightWidth: widerRight)
            if other.score >= best.score { best = other }
        }

        let x0 = (width - best.leftWidth - spacing - best.rightWidth) / 2
        let leftOrigin = CGPoint(x: x0, y: max(0, (height - best.left.height) / 2))
        let rightX = x0 + best.leftWidth + spacing
        let below = best.headerHeight + spacing
        let rightOrigin = CGPoint(x: rightX, y: below + max(0, (height - below - best.right.height) / 2))
        return Frames(
            header: CGRect(x: rightX, y: 0, width: best.rightWidth, height: best.headerHeight),
            items: best.left.frames.map { $0.offsetBy(dx: leftOrigin.x, dy: leftOrigin.y) }
                + best.right.frames.map { $0.offsetBy(dx: rightOrigin.x, dy: rightOrigin.y) },
            split: best.split
        )
    }

    /// One column of rows, laid out from its top left corner.
    struct Column {
        var frames: [CGRect]
        /// The widest row.
        var width: Double
        var height: Double
        var scale: Double
        /// False when it's taller than its room even at the smallest scale.
        var fits: Bool
        /// Sum of the gauges' squared diameters.
        var area: Double

        init(_ slots: [Slot], indices: [Int], width: Double, height: Double, spacing: Double, rowHeight: (Int, Double) -> Double) {
            let rows = DashArrangement.rows(slots)
            var fixed: [Int: Double] = [:]
            for (position, slot) in slots.enumerated() where slot == .row {
                fixed[position] = rowHeight(indices[position], width)
            }
            func diameter(_ position: Int, _ scale: Double) -> Double? {
                guard case .gauge(let size) = slots[position] else { return nil }
                return max(0, size.share * (width + spacing) - spacing) * scale
            }
            func heightOfRow(_ row: Range<Int>, _ scale: Double) -> Double {
                row.map { diameter($0, scale) ?? fixed[$0] ?? 0 }.max() ?? 0
            }
            func total(_ scale: Double) -> Double {
                rows.reduce(spacing * Double(max(rows.count - 1, 0))) { $0 + heightOfRow($1, scale) }
            }

            var scale = 1.0
            var fits = true
            if total(1) > height {
                var low = DashArrangement.minimumScale, high = 1.0
                if total(low) > height {
                    fits = false
                } else {
                    for _ in 0..<30 {
                        let middle = (low + high) / 2
                        if total(middle) > height { high = middle } else { low = middle }
                    }
                }
                scale = low
            }

            var frames = Array(repeating: CGRect.zero, count: slots.count)
            var y = 0.0
            var widest = 0.0
            var area = 0.0
            for row in rows {
                let rowHeight = heightOfRow(row, scale)
                let widths = row.map { diameter($0, scale) ?? width }
                let rowWidth = widths.reduce(0, +) + spacing * Double(row.count - 1)
                var x = (width - rowWidth) / 2
                for (position, itemWidth) in zip(row, widths) {
                    let isGauge = diameter(position, scale) != nil
                    let itemHeight = isGauge ? itemWidth : fixed[position] ?? 0
                    frames[position] = CGRect(x: x, y: y + (rowHeight - itemHeight) / 2, width: itemWidth, height: itemHeight)
                    if isGauge { area += itemWidth * itemWidth }
                    x += itemWidth + spacing
                }
                widest = max(widest, rowWidth)
                y += rowHeight + spacing
            }
            self.frames = frames
            self.width = widest
            self.height = total(scale)
            self.scale = scale
            self.fits = fits
            self.area = area
        }
    }
}
