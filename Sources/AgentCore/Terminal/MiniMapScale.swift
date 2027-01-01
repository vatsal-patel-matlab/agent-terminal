import Foundation

/// Where each row of a terminal is on its mini-map, and which row is at a point.
public struct MiniMapScale: Equatable, Sendable {
    public struct Sample: Equatable, Sendable {
        public let row: Int
        /// On a whole point, so the small blocks stay sharp.
        public let y: Double
    }

    /// Cells of one colour next to each other.
    public struct Run<Ink: Equatable>: Equatable {
        public let start: Int
        public let count: Int
        public let ink: Ink
    }

    /// Short output stays at the top instead of filling the whole strip.
    public static let maxRowHeight = 2.0
    /// With 10,000 rows the visible part would be too thin to grab.
    public static let minMarkHeight = 14.0

    public let rows: Int
    public let visibleRows: Int
    public let height: Double

    public init(rows: Int, visibleRows: Int, height: Double) {
        self.rows = max(0, rows)
        self.visibleRows = min(max(0, visibleRows), self.rows)
        self.height = height.isFinite ? max(0, height) : 0
    }

    public var rowHeight: Double { rows > 0 ? min(Self.maxRowHeight, height / Double(rows)) : 0 }

    /// The rows to draw: all of them, or one for each point when there are more rows than points.
    public var samples: [Sample] {
        let count = rowHeight >= 1 ? rows : min(rows, Int(height))
        let step = count > 0 ? rowHeight * Double(rows) / Double(count) : 0
        return (0 ..< count).map { Sample(row: $0 * rows / count, y: (Double($0) * step).rounded(.down)) }
    }

    /// The visible part, when `top` is its first row. Always inside the strip.
    public func mark(top: Int) -> (y: Double, height: Double) {
        let markHeight = min(height, max(Self.minMarkHeight, Double(visibleRows) * rowHeight))
        let y = Double(limited(Double(top))) * rowHeight
        return (min(y, max(0, height - markHeight)), markHeight)
    }

    /// How many rows below the top the mouse holds the mark. Outside the mark, it takes its middle.
    public func grab(at y: Double, top: Int) -> Double {
        let mark = mark(top: top)
        guard rowHeight > 0, y >= mark.y, y <= mark.y + mark.height else { return Double(visibleRows) / 2 }
        return y / rowHeight - Double(top)
    }

    /// The row that should be the first visible one when the mouse is at `y`.
    public func top(at y: Double, grab: Double) -> Int {
        rowHeight > 0 ? limited(y / rowHeight - grab) : 0
    }

    private func limited(_ row: Double) -> Int {
        Int(row.limited(to: 0 ... Double(rows - visibleRows)).rounded())
    }

    /// Nil is an empty cell.
    public static func runs<Ink>(_ cells: [Ink?]) -> [Run<Ink>] {
        var runs: [Run<Ink>] = []
        for (index, ink) in cells.enumerated() {
            guard let ink else { continue }
            if let last = runs.last, last.ink == ink, last.start + last.count == index {
                runs[runs.count - 1] = Run(start: last.start, count: last.count + 1, ink: ink)
            } else {
                runs.append(Run(start: index, count: 1, ink: ink))
            }
        }
        return runs
    }
}
