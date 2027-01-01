import AgentCore
import Testing

private let a = PaneID(), b = PaneID(), c = PaneID()

/// Tab bar: [a | b side by side], [c]
private func splitWorkspace() -> WorkspaceModel {
    var model = WorkspaceModel(initialPane: a)
    model.splitFocused(axis: .vertical, newPane: b)
    model.addTab(c)
    return model
}

@Test func splitGetsItsOwnTab() {
    let model = splitWorkspace()
    #expect(model.tabs == [a, b, c])
    #expect(model.groups.count == 2)
    #expect(Set(model.tabs.map(model.title(of:))).count == 3)
}

@Test(arguments: [(a, b), (b, a)])
func closingOneSideKeepsTheOther(closed: PaneID, kept: PaneID) {
    var model = splitWorkspace()
    model.focus(closed)
    model.close(closed)
    #expect(model.tabs == [kept, c])
    #expect(model.focusedPane == kept)
}

@Test func closingABackgroundTabKeepsYourPlace() {
    var model = splitWorkspace()
    model.close(a)
    #expect(model.focusedPane == c)
}

@Test func closingTheLastTabLeavesAFreshOne() {
    var model = WorkspaceModel(initialPane: a)
    model.close(a, replacement: b)
    #expect(model.tabs == [b])
    #expect(model.focusedPane == b)
}

@Test func droppingATabPutsItSideBySide() {
    var model = splitWorkspace()
    let result1 = model.move(c, beside: a, edge: .left)
    #expect(result1)
    #expect(model.tabs == [c, a, b])
    #expect(model.groups.count == 1)
    #expect(model.focusedPane == c)
}

@Test func droppingWithinTheSameSplitRearrangesIt() {
    var model = splitWorkspace()
    let result2 = model.move(a, beside: b, edge: .down)
    #expect(result2)
    #expect(model.tabs == [b, a, c])
    guard case .branch(let axis, _, _, _) = model.selectedGroup.root else {
        Issue.record("expected a split")
        return
    }
    #expect(axis == .horizontal)
}

@Test func droppingATabOnItselfDoesNothing() {
    var model = splitWorkspace()
    let before = model
    let result3 = model.move(a, beside: a, edge: .right)
    #expect(!result3)
    let result4 = model.move(PaneID(), beside: a, edge: .right)
    #expect(!result4)
    #expect(model == before)
}

@Test func draggingOutOfASplitSeparatesIt() {
    var model = splitWorkspace()
    let result5 = model.moveTab(a, toGap: 3)
    #expect(result5)
    #expect(model.tabs == [b, c, a])
    #expect(model.groups.count == 3)
}

@Test func reorderingKeepsSplitsTogether() {
    var model = splitWorkspace()
    let result6 = model.moveTab(c, toGap: 0)
    #expect(result6)
    #expect(model.tabs == [c, a, b])
    #expect(model.groups.count == 2)
    let result7 = model.moveTab(c, toGap: 2)
    #expect(result7)
    #expect(model.tabs == [a, b, c])
}

@Test(arguments: [2, 3, 9, -1])
func droppingInTheSamePlaceDoesNothing(gap: Int) {
    var model = splitWorkspace()
    let result8 = model.moveTab(c, toGap: gap)
    #expect(!result8)
}

@Test func hiddenTabsLeaveTheirGroups() {
    let model = splitWorkspace() // (a | b), c
    #expect(model.shownGroups(hiding: []) == [[a, b], [c]])
    #expect(model.shownGroups(hiding: [a]) == [[b], [c]])
    #expect(model.shownGroups(hiding: [c]) == [[a, b]])
    #expect(model.shownGroups(hiding: [a, b, c]).isEmpty)
}

@Test func draggingCountsOnlyTheShownTabs() {
    let hidden = PaneID(), last = PaneID()
    var model = WorkspaceModel(initialPane: a)
    [hidden, b, last].forEach { model.addTab($0) }
    for gap in [0, 1, 3, -1] {
        let moved = model.moveTab(a, toGap: gap, hiding: [hidden, last])
        #expect(!moved)
    }
    let moved = model.moveTab(a, toGap: 2, hiding: [hidden, last])
    #expect(moved)
    #expect(model.tabs == [hidden, b, a, last])
    let movedBack = model.moveTab(a, toGap: 0, hiding: [hidden, last])
    #expect(movedBack)
    #expect(model.tabs == [hidden, a, b, last])
}

@Test func resizingOneSplitLeavesTheOthersAlone() {
    var model = splitWorkspace()
    model.move(c, beside: a, edge: .left) // ((c | a) | b)
    model.updateRatio(splitBefore: b, ratio: 0.7)
    guard case .branch(_, let outer, .branch(_, let inner, _, _), _) = model.selectedGroup.root else {
        Issue.record("expected a nested split")
        return
    }
    #expect(outer == 0.7)
    #expect(inner == 0.5)
}

@Test func dropEdgeIsTheNearestSide() {
    #expect(FocusDirection.nearestEdge(x: 0.1, y: 0.5) == .left)
    #expect(FocusDirection.nearestEdge(x: 0.9, y: 0.5) == .right)
    #expect(FocusDirection.nearestEdge(x: 0.5, y: 0.1) == .up)
    #expect(FocusDirection.nearestEdge(x: 0.5, y: 0.9) == .down)
}

@Test func aPaneBesideAnotherLeavesTheFocusAlone() {
    let first = PaneID(), second = PaneID(), browser = PaneID()
    var model = WorkspaceModel(initialPane: first)
    model.addTab(second)
    let isBeside = model.addBeside(first, newPane: browser)
    #expect(isBeside)
    #expect(model.focusedPane == second)
    #expect(model.tabs == [first, browser, second])
    model.focus(first)
    #expect(model.focusedPane == first)
    let wasAdded = model.addBeside(PaneID(), newPane: PaneID())
    #expect(!wasAdded)
    #expect(model.tabs.count == 3)
}
