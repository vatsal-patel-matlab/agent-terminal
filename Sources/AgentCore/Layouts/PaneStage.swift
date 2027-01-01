/// What is on screen of the tab in front: all its panes, or one alone in focus and zen mode.
public struct PaneStage: Equatable, Sendable {
    public let root: PaneTreeNode
    public let hasHeader: Bool
    /// Panes that run on without being seen. Zen mode shows no header, so nothing there tells it.
    public let hiddenCount: Int

    public init(tree: PaneTree, isFocusMode: Bool, isZenMode: Bool) {
        let count = tree.paneCount
        let isAlone = isZenMode || isFocusMode
        root = isAlone ? .leaf(tree.focusedPaneID) : tree.root
        hasHeader = count > 1 && !isZenMode
        hiddenCount = isAlone ? count - 1 : 0
    }

    public var panes: [PaneID] { root.panes }

    /// The same views can show it. Divider positions and the count do not matter.
    public func hasSameShape(as other: PaneStage) -> Bool {
        hasHeader == other.hasHeader && root.hasSameShape(as: other.root)
    }
}
