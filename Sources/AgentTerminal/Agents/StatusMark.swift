import AgentCore
import AppKit

/// The drawing of one status. Every mark is made of the same rounded bar, like a terminal cursor.
struct StatusMark {
    static let gridSize: CGFloat = 16
    static let barWidth: CGFloat = 2.25

    let color: NSColor
    /// One path per bar, on a 16 x 16 grid with the origin at the bottom left.
    let bars: [CGPath]

    init?(_ status: AgentStatus) {
        switch status {
        case .noAgent:
            return nil
        case .ready:
            color = Theme.mutedText
            bars = [Self.line((8, 5), (8, 11))]
        case .working:
            color = Theme.statusWorking
            bars = Self.wave(heights: [5, 10, 5])
        case .waitingPermission:
            color = Theme.statusPermission
            bars = [Self.line((5.5, 3.5), (5.5, 12.5)), Self.line((10.5, 3.5), (10.5, 12.5))]
        case .askingQuestion:
            color = Theme.statusQuestion
            bars = [Self.line((3, 12), (7, 8), (3, 4)), Self.line((9.5, 4), (13.5, 4))]
        case .done:
            color = Theme.statusDone
            bars = [Self.line((2.5, 8), (6.25, 4.25), (13.5, 11.5))]
        case .failed:
            color = Theme.statusFailed
            // The dot has a tiny length, so its round ends are always drawn.
            bars = [Self.line((8, 13), (8, 7.5)), Self.line((8, 3.25), (8, 3.26))]
        }
    }

    /// Three upright bars around the middle of the grid.
    static func wave(heights: [CGFloat]) -> [CGPath] {
        zip([3.5, 8, 12.5], heights).map { x, height in
            line((x, 8 - height / 2), (x, 8 + height / 2))
        }
    }

    private static func line(_ points: (CGFloat, CGFloat)...) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        return path
    }
}
