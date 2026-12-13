import Testing
import TuneDashCore

@Suite struct DashLayoutTests {
    private func elements(_ layout: DashLayout) -> [DashElement] {
        layout.items.map(\.element)
    }

    @Test func standardMatchesTheFixedDashboard() {
        #expect(elements(.standard) == [.revCounter, .rpmReadout, .temperature, .battery, .advance, .driveTile])
        #expect(DashLayout.standard.size(of: .revCounter) == .large)
        #expect(DashLayout.standard.size(of: .battery) == .small)
        #expect(DashLayout.standard.hidden == [.speedometer, .gForce])
    }

    @Test func keepsTheFirstOfEachAndAlwaysTheDriveTile() {
        let layout = DashLayout([DashItem(.battery, .medium), DashItem(.revCounter), DashItem(.battery, .large)])
        #expect(elements(layout) == [.battery, .revCounter, .driveTile])
        #expect(layout.size(of: .battery) == .medium)
    }

    @Test func rowsHaveNoSize() {
        let layout = DashLayout([DashItem(.rpmReadout, .small)])
        #expect(layout.size(of: .rpmReadout) == .large)
        var changed = layout
        changed.setSize(.small, of: .driveTile)
        #expect(changed == layout)
    }

    @Test func movesToAnIndex() {
        var layout = DashLayout.standard
        layout.move(.driveTile, to: 0)
        #expect(elements(layout) == [.driveTile, .revCounter, .rpmReadout, .temperature, .battery, .advance])
        layout.move(.driveTile, to: 99)
        #expect(elements(layout) == elements(.standard))
        layout.move(.revCounter, to: 3)
        #expect(elements(layout) == [.rpmReadout, .temperature, .battery, .revCounter, .advance, .driveTile])
    }

    @Test func movesByAnOffset() {
        var layout = DashLayout.standard
        layout.move(.battery, by: -1)
        #expect(elements(layout) == [.revCounter, .rpmReadout, .battery, .temperature, .advance, .driveTile])
        layout.move(.revCounter, by: -1)
        #expect(elements(layout).first == .revCounter)
    }

    @Test func removesAllButTheDriveTile() {
        var layout = DashLayout.standard
        layout.remove(.revCounter)
        layout.remove(.driveTile)
        #expect(elements(layout) == [.rpmReadout, .temperature, .battery, .advance, .driveTile])
        #expect(layout.hidden == [.revCounter, .speedometer, .gForce])
    }

    @Test func addsGaugesAfterTheLastGauge() {
        var layout = DashLayout.standard
        layout.add(.speedometer)
        #expect(elements(layout) == [.revCounter, .rpmReadout, .temperature, .battery, .advance, .speedometer, .driveTile])
        #expect(layout.size(of: .speedometer) == .medium)
        layout.add(.speedometer)
        #expect(layout.items.count == 7)
    }

    @Test func addsTheReadoutUnderTheRevCounter() {
        var layout = DashLayout.standard
        layout.remove(.rpmReadout)
        layout.move(.revCounter, to: 3)
        layout.add(.rpmReadout)
        #expect(elements(layout) == [.temperature, .battery, .advance, .revCounter, .rpmReadout, .driveTile])
    }

    @Test func addsAtTheTopWithoutGauges() {
        var layout = DashLayout([DashItem(.driveTile)])
        layout.add(.battery)
        #expect(elements(layout) == [.battery, .driveTile])
    }

    @Test func sizesStepRound() {
        #expect(DashSize.small.next == .medium)
        #expect(DashSize.large.next == .small)
        #expect(DashSize.small < .large)
        #expect(DashSize.small.smaller == nil)
    }

    @Test func storesAndRestores() throws {
        var layout = DashLayout.twinDials
        layout.setSize(.large, of: .temperature)
        let restored = try #require(DashLayout(rawValue: layout.rawValue))
        #expect(restored == layout)
    }

    @Test func skipsElementsItDoesNotKnow() throws {
        let raw = #"{"items":[{"element":"oilPressure","size":"small"},{"element":"battery","size":"huge"},{"element":"driveTile"}],"version":2}"#
        let layout = try #require(DashLayout(rawValue: raw))
        #expect(elements(layout) == [.battery, .driveTile])
        #expect(layout.size(of: .battery) == .small)
    }

    @Test func rejectsGarbage() {
        #expect(DashLayout(rawValue: "") == nil)
        #expect(DashLayout(rawValue: "[1, 2]") == nil)
    }
}
