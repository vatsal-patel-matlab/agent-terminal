/// How much bigger or smaller the text of single panes is than the general size. Gone when the pane closes.
public struct TextSizes: Equatable, Sendable {
    private static let allowed = Double(TextSizeRule.allowed.lowerBound) ... Double(TextSizeRule.allowed.upperBound)

    private var differences: [PaneID: Double] = [:]

    public init() {}

    public func size(of pane: PaneID, general: Double) -> Double {
        (general + (differences[pane] ?? 0)).limited(to: Self.allowed)
    }

    /// At the limit it stops counting, so the way back starts at once.
    public mutating func change(_ pane: PaneID, by points: Double, general: Double) {
        let size = (size(of: pane, general: general) + points).limited(to: Self.allowed)
        differences[pane] = size - general
    }

    public mutating func reset(_ pane: PaneID) {
        differences[pane] = nil
    }
}
