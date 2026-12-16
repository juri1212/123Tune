import CoreGraphics
import Testing
import TuneDashCore

@Suite struct DashArrangementTests {
    typealias Slot = DashArrangement.Slot

    private let spacing = 16.0
    private func header(_: Double) -> Double { 44 }
    private func rowHeight(_: Int, _: Double) -> Double { 60 }

    private func slots(_ layout: DashLayout) -> [Slot] {
        layout.items.map { $0.element.isGauge ? .gauge($0.size) : .row }
    }

    @Test func packsRowsByShare() {
        let rows = DashArrangement.rows([
            .gauge(.large), .row, .gauge(.small), .gauge(.small), .gauge(.small), .gauge(.small),
            .gauge(.medium), .gauge(.small), .gauge(.medium), .row,
        ])
        #expect(rows == [0..<1, 1..<2, 2..<5, 5..<7, 7..<9, 9..<10])
    }

    @Test func fillsTheWidthUpright() {
        let frames = DashArrangement.upright(
            slots(.standard), in: CGSize(width: 370, height: 2000), spacing: spacing, maxWidth: 560,
            header: header, rowHeight: rowHeight
        )
        #expect(frames.header == CGRect(x: 0, y: 0, width: 370, height: 44))
        let rev = frames.items[0]
        #expect(rev.width == 370 && rev.height == 370)
        // Three small gauges and two gaps make up the width.
        let small = frames.items[2...4]
        #expect(small.allSatisfy { abs($0.width - (386.0 / 3 - 16)) < 1e-9 })
        #expect(abs(small.last!.maxX - 370) < 1e-9)
        #expect(small.first!.minX == 0)
        // Below each other, with the spacing between.
        #expect(abs(frames.items[1].minY - (rev.maxY + spacing)) < 1e-9)
        #expect(abs(frames.items[2].minY - (frames.items[1].maxY + spacing)) < 1e-9)
    }

    @Test func centresWhatIsShorterThanTheRoom() {
        let frames = DashArrangement.upright(
            slots(.standard), in: CGSize(width: 370, height: 2000), spacing: spacing, maxWidth: 560,
            header: header, rowHeight: rowHeight
        )
        let top = frames.items.map(\.minY).min()! - (44 + spacing)
        let bottom = 2000 - frames.items.map(\.maxY).max()!
        #expect(abs(top - bottom) < 1e-6)
    }

    @Test func shrinksGaugesToFitTheHeight() {
        let size = CGSize(width: 370, height: 600)
        let frames = DashArrangement.upright(
            slots(.standard), in: size, spacing: spacing, maxWidth: 560, header: header, rowHeight: rowHeight
        )
        let bottom = frames.items.map(\.maxY).max()!
        #expect(abs(bottom - 600) < 0.01)
        // The rows keep their full width; gauges shrink together and stay centred.
        #expect(frames.items[1].width == 370)
        let rev = frames.items[0]
        #expect(rev.width < 370)
        #expect(abs(rev.midX - 185) < 1e-9)
        let small = frames.items[2]
        #expect(abs(small.width / rev.width - (386.0 / 3 - 16) / 370) < 1e-6)
    }

    @Test func staysNarrowOnAWideScreen() {
        let frames = DashArrangement.upright(
            slots(.standard), in: CGSize(width: 800, height: 3000), spacing: spacing, maxWidth: 540,
            header: header, rowHeight: rowHeight
        )
        #expect(frames.items[0].width == 540)
        #expect(frames.items[0].minX == 130)
        #expect(frames.header.width == 800)
    }

    @Test func putsTheRevCounterLeftOnItsSide() {
        let size = CGSize(width: 724, height: 360)
        let frames = DashArrangement.sideways(slots(.standard), in: size, spacing: spacing, header: header, rowHeight: rowHeight)
        #expect(frames.split == 1)
        let rev = frames.items[0]
        // As tall as the screen, and the right column takes what's left of the width.
        #expect(abs(rev.height - 360) < 0.01)
        #expect(abs(frames.header.minX - (rev.maxX + spacing)) < 0.01)
        #expect(abs(frames.header.maxX - 724) < 0.01)
        #expect(frames.items[1...].allSatisfy { $0.minX >= frames.header.minX - 1e-6 })
        #expect(frames.items.allSatisfy { $0.maxY <= 360 + 0.01 && $0.minY >= -0.01 })
        #expect(frames.items[1].minY >= frames.header.maxY + spacing - 0.01)
    }

    @Test func keepsTwinDialsTogetherOnTheLeft() {
        let frames = DashArrangement.sideways(
            slots(.twinDials), in: CGSize(width: 724, height: 360), spacing: spacing, header: header, rowHeight: rowHeight
        )
        #expect(frames.split == 2)
        #expect(frames.items[0].minY == frames.items[1].minY)
        #expect(frames.items[0].width == frames.items[1].width)
    }

    @Test func leftColumnHoldsEnoughToFill() {
        // Three small gauges and the tile: the gauges are largest all on the left.
        let layout = DashLayout([DashItem(.temperature), DashItem(.battery), DashItem(.advance), DashItem(.driveTile)])
        let frames = DashArrangement.sideways(
            slots(layout), in: CGSize(width: 724, height: 360), spacing: spacing, header: header, rowHeight: rowHeight
        )
        #expect(frames.split == 3)
    }

    @Test func goesUprightWithoutGauges() {
        let frames = DashArrangement.sideways(
            [.row], in: CGSize(width: 724, height: 360), spacing: spacing, header: header, rowHeight: rowHeight
        )
        #expect(frames.split == 0)
        #expect(frames.items[0].width == 480)
    }
}
