@testable import AgentCore
import Testing

@Suite struct MiniMapScaleTests {
    @Test func shortOutputStaysAtTheTop() {
        let scale = MiniMapScale(rows: 50, visibleRows: 50, height: 800)
        #expect(scale.rowHeight == 2)
        #expect(scale.samples.count == 50)
        #expect(scale.samples.last == .init(row: 49, y: 98))
        #expect(scale.mark(top: 0) == (0, 100))
        #expect(scale.top(at: 700, grab: 25) == 0)
    }

    @Test func moreRowsThanPointsAreSampled() {
        let scale = MiniMapScale(rows: 10_050, visibleRows: 50, height: 600)
        let samples = scale.samples
        #expect(samples.count == 600)
        #expect(samples.first == .init(row: 0, y: 0))
        #expect(samples.allSatisfy { $0.row < 10_050 && $0.y < 600 })
        #expect(Set(samples.map(\.y)).count == 600)
        let end = scale.mark(top: 10_000)
        #expect(end.height == MiniMapScale.minMarkHeight)
        #expect(end.y + end.height == 600)
    }

    @Test(arguments: [(200, 300.0), (290, 300.0), (301, 300.0), (10_050, 433.5), (1, 1.0)])
    func everySampleIsOnAPointOfItsOwn(rows: Int, height: Double) {
        let samples = MiniMapScale(rows: rows, visibleRows: 20, height: height).samples
        #expect(Set(samples.map(\.y)).count == samples.count)
        #expect(Set(samples.map(\.row)).count == samples.count)
        #expect(samples.allSatisfy { $0.y < height && $0.row < rows })
    }

    @Test func aClickGoesThereAndADragStartsWithoutAJump() {
        let scale = MiniMapScale(rows: 1000, visibleRows: 50, height: 500)
        let far = scale.grab(at: 250, top: 0)
        #expect(scale.top(at: 250, grab: far) == 475)
        #expect(scale.top(at: 0, grab: far) == 0)
        #expect(scale.top(at: 5000, grab: far) == 950)
        for top in [0, 1, 475, 949, 950] {
            let y = scale.mark(top: top).y + 3
            #expect(scale.top(at: y, grab: scale.grab(at: y, top: top)) == top)
        }
    }

    @Test(arguments: [(0, 0, 100.0), (-5, -5, 100.0), (10, 50, 0.0), (10, 5, -.infinity), (10, 5, .nan)])
    func brokenSizesAreHarmless(rows: Int, visible: Int, height: Double) {
        let scale = MiniMapScale(rows: rows, visibleRows: visible, height: height)
        #expect(scale.samples.isEmpty)
        #expect(scale.top(at: .nan, grab: 0) == 0)
        #expect(scale.top(at: 50, grab: scale.grab(at: 50, top: 9)) == 0)
        #expect(scale.mark(top: 99).y == 0)
    }

    @Test func cellsOfOneColourAreOneRun() {
        #expect(MiniMapScale.runs(["a", "a", nil, "a", "b"]) == [
            .init(start: 0, count: 2, ink: "a"), .init(start: 3, count: 1, ink: "a"), .init(start: 4, count: 1, ink: "b"),
        ])
        #expect(MiniMapScale.runs([nil, nil] as [String?]).isEmpty)
    }
}
