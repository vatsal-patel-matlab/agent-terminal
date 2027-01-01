/// Arrangements that are always there. They have no commands.
public enum LayoutPreset: String, CaseIterable, Sendable {
    case columns2, columns3, rows2, grid, large

    public var name: String {
        switch self {
        case .columns2: return "Two Columns"
        case .columns3: return "Three Columns"
        case .rows2: return "Two Rows"
        case .grid: return "Grid, 2 by 2"
        case .large: return "One Large, Two at the Right"
        }
    }

    public func tree(folder: String) -> SavedPaneTree {
        let pane = SavedPaneTree.pane(SavedPane(folder: folder))
        let rows = SavedPaneTree.split(axis: .horizontal, ratio: 0.5, first: pane, second: pane)
        func columns(_ ratio: Double, _ first: SavedPaneTree, _ second: SavedPaneTree) -> SavedPaneTree {
            .split(axis: .vertical, ratio: ratio, first: first, second: second)
        }
        switch self {
        case .columns2: return columns(0.5, pane, pane)
        case .columns3: return columns(1.0 / 3, pane, columns(0.5, pane, pane))
        case .rows2: return rows
        case .grid: return columns(0.5, rows, rows)
        case .large: return columns(0.62, pane, rows)
        }
    }
}
