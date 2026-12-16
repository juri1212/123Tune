import SwiftUI
import TuneDashCore

/// What a subview of `DashGrid` is: the header, or an element of the dashboard.
nonisolated enum DashGridSlot: Equatable {
    case header
    case item(DashArrangement.Slot)
}

nonisolated private struct DashGridSlotKey: LayoutValueKey {
    static let defaultValue = DashGridSlot.item(.row)
}

extension View {
    /// How `DashGrid` places this subview.
    func dashGridSlot(_ slot: DashGridSlot) -> some View {
        layoutValue(key: DashGridSlotKey.self, value: slot)
    }
}

/// Lays out the dashboard as `DashArrangement` works it out: the header on top, the
/// elements in rows below, in the order of the subviews. On its side (clearly wider than
/// tall) the elements go into two columns, the header over the right one.
struct DashGrid: Layout {
    var spacing: CGFloat = 16
    /// Widest the column gets upright, so an iPad doesn't get a giant rev counter.
    var maxWidth: CGFloat = 520

    static func isSideways(_ size: CGSize) -> Bool {
        size.width > size.height * 1.15
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 390, height: 760))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let header = subviews.firstIndex { $0[DashGridSlotKey.self] == .header }
        let items = subviews.indices.filter { $0 != header }
        let slots: [DashArrangement.Slot] = items.map {
            if case .item(let slot) = subviews[$0][DashGridSlotKey.self] { slot } else { .row }
        }

        func height(_ subview: Int, _ width: Double) -> Double {
            Double(subviews[subview].sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
        }
        let headerHeight = { (width: Double) in header.map { height($0, width) } ?? 0 }
        let rowHeight = { (index: Int, width: Double) in height(items[index], width) }

        let frames = Self.isSideways(bounds.size)
            ? DashArrangement.sideways(slots, in: bounds.size, spacing: spacing, header: headerHeight, rowHeight: rowHeight)
            : DashArrangement.upright(slots, in: bounds.size, spacing: spacing, maxWidth: maxWidth, header: headerHeight, rowHeight: rowHeight)

        func place(_ subview: Int, _ frame: CGRect) {
            subviews[subview].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
        if let header { place(header, frames.header) }
        for (index, subview) in items.enumerated() {
            place(subview, frames.items[index])
        }
    }
}
