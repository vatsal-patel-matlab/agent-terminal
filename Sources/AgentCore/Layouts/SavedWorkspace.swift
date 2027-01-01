/// All tabs, to open them again when the app starts.
public struct SavedWorkspace: Codable, Equatable, Sendable {
    public static let fileName = "tabs.json"

    public struct Group: Codable, Equatable, Sendable {
        public var tree: SavedPaneTree
        /// Counts the panes of this group in tab bar order.
        public var focused: Int
    }

    public var groups: [Group]
    public var selectedGroup: Int

    public init(_ model: WorkspaceModel, pane: (PaneID) -> SavedPane) {
        groups = model.groups.map { group in
            Group(
                tree: SavedPaneTree(group.root, pane: pane),
                focused: group.paneIDs().firstIndex(of: group.focusedPaneID) ?? 0
            )
        }
        selectedGroup = model.selectedGroupIndex
    }

    /// Nil when nothing in it can be opened. Groups over the limit are left out.
    public func opened() -> (model: WorkspaceModel, panes: [OpenedPane])? {
        var trees: [PaneTree] = []
        var panes: [OpenedPane] = []
        var selected = 0
        for (index, saved) in groups.enumerated() {
            guard let (tree, added) = saved.tree.opened(), panes.count + added.count <= SavedPaneTree.maxPanes else { continue }
            var group = tree
            if added.indices.contains(saved.focused) { _ = group.setFocus(added[saved.focused].id) }
            if index == selectedGroup { selected = trees.count }
            trees.append(group)
            panes += added
        }
        let titles = panes.map { ($0.id, $0.saved.shownTitle) }
        return WorkspaceModel(groups: trees, titles: titles, selectedGroupIndex: selected).map { ($0, panes) }
    }
}
