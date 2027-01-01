import Foundation

/// Every pane has its own tab. Panes shown side by side share a group.
public struct WorkspaceModel: Equatable, Sendable {
    public private(set) var groups: [PaneTree]
    public private(set) var selectedGroupIndex = 0
    private var titles: [PaneID: String] = [:]

    public init(initialPane: PaneID = PaneID()) {
        groups = [PaneTree(initialPane: initialPane)]
        titles[initialPane] = unusedTitle()
    }

    /// Nil without groups. A pane without a title gets a new one.
    init?(groups: [PaneTree], titles: [(PaneID, String)], selectedGroupIndex: Int) {
        guard groups.indices.contains(selectedGroupIndex) else { return nil }
        self.groups = groups
        self.selectedGroupIndex = selectedGroupIndex
        titles.forEach { rename($0.0, to: $0.1) }
        for pane in tabs where self.titles[pane] == nil { self.titles[pane] = unusedTitle() }
    }

    /// All panes in tab bar order.
    public var tabs: [PaneID] { groups.flatMap { $0.paneIDs() } }
    public var selectedGroup: PaneTree { groups[selectedGroupIndex] }
    public var focusedPane: PaneID { selectedGroup.focusedPaneID }

    /// The tab bar without some tabs, which stay open.
    public func shownGroups(hiding hidden: Set<PaneID>) -> [[PaneID]] {
        groups.map { $0.paneIDs().filter { !hidden.contains($0) } }.filter { !$0.isEmpty }
    }

    public func title(of pane: PaneID) -> String {
        titles[pane] ?? ""
    }

    @discardableResult
    public mutating func focus(_ pane: PaneID) -> Bool {
        guard let index = groupIndex(of: pane) else { return false }
        selectedGroupIndex = index
        return groups[index].setFocus(pane)
    }

    public mutating func moveFocus(direction: FocusDirection) {
        _ = groups[selectedGroupIndex].moveFocus(direction: direction)
    }

    public mutating func rename(_ pane: PaneID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard groupIndex(of: pane) != nil, !trimmed.isEmpty else { return }
        titles[pane] = trimmed
    }

    public mutating func updateRatio(splitBefore pane: PaneID, ratio: Double) {
        guard let index = groupIndex(of: pane) else { return }
        groups[index].updateRatio(splitBefore: pane, ratio: ratio)
    }

    /// A tab that opens by itself is not focused, so it does not take the keyboard.
    public mutating func addTab(_ pane: PaneID, focused: Bool = true) {
        titles[pane] = unusedTitle()
        groups.append(PaneTree(initialPane: pane))
        if focused { focus(pane) }
    }

    /// Several panes side by side, in front of the others.
    public mutating func addGroup(_ group: PaneTree) {
        groups.append(group)
        for pane in group.paneIDs() { titles[pane] = unusedTitle() }
        focus(group.focusedPaneID)
    }

    public mutating func splitFocused(axis: SplitAxis, newPane: PaneID) {
        titles[newPane] = unusedTitle()
        _ = groups[selectedGroupIndex].split(paneID: focusedPane, axis: axis, newPane: newPane)
    }

    /// Closes only this pane. Closing the last one leaves `replacement` in its place.
    public mutating func close(_ pane: PaneID, replacement: @autoclosure () -> PaneID = PaneID()) {
        guard let index = groupIndex(of: pane) else { return }
        guard tabs.count > 1 else {
            self = WorkspaceModel(initialPane: replacement())
            return
        }
        let focusedBefore = focusedPane
        detach(pane)
        titles[pane] = nil
        if !focus(focusedBefore) {
            selectedGroupIndex = min(index, groups.count - 1)
        }
    }

    /// Puts `pane` next to `target`, taking it out of wherever it was.
    @discardableResult
    public mutating func move(_ pane: PaneID, beside target: PaneID, edge: FocusDirection) -> Bool {
        guard pane != target, groupIndex(of: pane) != nil, groupIndex(of: target) != nil else { return false }
        detach(pane)
        guard let index = groupIndex(of: target) else { return false }
        _ = groups[index].split(paneID: target, axis: edge.axis, newPane: pane, newPaneFirst: edge.isLeading)
        return focus(pane)
    }

    /// Moves a tab to a gap in the tab bar (0 is before the first tab).
    /// A tab that was side by side with others becomes a tab on its own.
    @discardableResult
    public mutating func moveTab(_ pane: PaneID, toGap gap: Int) -> Bool {
        guard let tabIndex = tabs.firstIndex(of: pane), let source = groupIndex(of: pane),
              (0 ... tabs.count).contains(gap), gap != tabIndex, gap != tabIndex + 1
        else { return false }
        let starts = groupStarts()
        let sourceRange = starts[source] ..< starts[source] + groups[source].paneIDs().count
        if gap > sourceRange.lowerBound, gap < sourceRange.upperBound { return false }

        var destination = starts.filter { $0 < gap }.count
        if sourceRange.count == 1, source < destination { destination -= 1 }
        detach(pane)
        groups.insert(PaneTree(initialPane: pane), at: destination)
        return focus(pane)
    }

    /// The same, where `shownGap` counts only the tabs that are not hidden.
    @discardableResult
    public mutating func moveTab(_ pane: PaneID, toGap shownGap: Int, hiding hidden: Set<PaneID>) -> Bool {
        let shown = shownGroups(hiding: hidden).flatMap { $0 }
        guard let shownIndex = shown.firstIndex(of: pane), (0 ... shown.count).contains(shownGap),
              shownGap != shownIndex, shownGap != shownIndex + 1
        else { return false }
        if shownGap < shown.count, let gap = tabs.firstIndex(of: shown[shownGap]) {
            return moveTab(pane, toGap: gap)
        }
        guard let last = shown.last, let lastIndex = tabs.firstIndex(of: last) else { return false }
        return moveTab(pane, toGap: lastIndex + 1)
    }

    private func groupStarts() -> [Int] {
        var next = 0
        return groups.map { group in
            defer { next += group.paneIDs().count }
            return next
        }
    }

    private func groupIndex(of pane: PaneID) -> Int? {
        groups.firstIndex { $0.paneIDs().contains(pane) }
    }

    private mutating func detach(_ pane: PaneID) {
        guard let index = groupIndex(of: pane) else { return }
        if groups[index].close(paneID: pane) == .empty {
            groups.remove(at: index)
        }
    }

    private func unusedTitle() -> String {
        var number = 1
        while titles.values.contains("Tab \(number)") { number += 1 }
        return "Tab \(number)"
    }
}
