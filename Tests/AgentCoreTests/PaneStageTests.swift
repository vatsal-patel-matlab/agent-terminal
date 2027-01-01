import Testing
@testable import AgentCore

private func threePanes() throws -> (tree: PaneTree, panes: [PaneID]) {
    let tree = try #require(LayoutPreset.large.tree(folder: "/").opened()).group
    return (tree, tree.paneIDs())
}

@Test func stageShowsEveryPaneNormally() throws {
    let (tree, panes) = try threePanes()
    let stage = PaneStage(tree: tree, isFocusMode: false, isZenMode: false)
    #expect(stage.panes == panes)
    #expect(stage.hasHeader)
    #expect(stage.hiddenCount == 0)
}

@Test func focusModeShowsOnlyTheFocusedPane() throws {
    var (tree, panes) = try threePanes()
    let first = PaneStage(tree: tree, isFocusMode: true, isZenMode: false)
    #expect(first.panes == [panes[0]])
    #expect(first.hasHeader)
    #expect(first.hiddenCount == 2)
    _ = tree.moveFocus(direction: .right)
    let next = PaneStage(tree: tree, isFocusMode: true, isZenMode: false)
    #expect(next.panes == [tree.focusedPaneID])
    #expect(!next.hasSameShape(as: first))
    #expect(tree.paneIDs() == panes)
}

@Test func zenModeHasNoHeader() throws {
    let (tree, panes) = try threePanes()
    let stage = PaneStage(tree: tree, isFocusMode: false, isZenMode: true)
    #expect(stage.panes == [panes[0]])
    #expect(!stage.hasHeader)
}

@Test func onePaneLooksTheSameInFocusMode() {
    let tree = PaneTree(initialPane: PaneID())
    let normal = PaneStage(tree: tree, isFocusMode: false, isZenMode: false)
    #expect(PaneStage(tree: tree, isFocusMode: true, isZenMode: false) == normal)
    #expect(!normal.hasHeader)
}

@Test func splittingAndClosingKeepFocusModeTidy() throws {
    var model = WorkspaceModel()
    let first = model.focusedPane, second = PaneID()
    model.splitFocused(axis: .vertical, newPane: second)
    var stage = PaneStage(tree: model.selectedGroup, isFocusMode: true, isZenMode: false)
    #expect(stage.panes == [second])
    #expect(stage.hiddenCount == 1)
    model.close(second)
    stage = PaneStage(tree: model.selectedGroup, isFocusMode: true, isZenMode: false)
    #expect(stage.panes == [first])
    #expect(stage.hiddenCount == 0)
}
