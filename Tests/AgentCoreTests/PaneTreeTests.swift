import AgentCore
import Testing

@Test func splitRightAddsPane() {
    let original = PaneID()
    var tree = PaneTree(initialPane: original)
    let added = PaneID()
    #expect(tree.split(paneID: original, axis: .vertical, newPane: added) == true)
    #expect(tree.paneIDs().count == 2)
    #expect(tree.focusedPaneID == added)
}

@Test func closeLastPaneEmptiesTree() {
    let only = PaneID()
    var tree = PaneTree(initialPane: only)
    #expect(tree.close(paneID: only) == .empty)
}

@Test func closeOneOfTwoFocusesRemaining() {
    let first = PaneID()
    let second = PaneID()
    var tree = PaneTree(initialPane: first)
    #expect(tree.split(paneID: first, axis: .vertical, newPane: second) == true)
    let outcome = tree.close(paneID: second)
    #expect(outcome == .focused(first))
    #expect(tree.paneIDs() == [first])
}

@Test func moveFocusBetweenSplitPanes() {
    let left = PaneID()
    let right = PaneID()
    var tree = PaneTree(initialPane: left)
    #expect(tree.split(paneID: left, axis: .vertical, newPane: right) == true)
    _ = tree.setFocus(left)
    #expect(tree.moveFocus(direction: .right) == true)
    #expect(tree.focusedPaneID == right)
    #expect(tree.moveFocus(direction: .left) == true)
    #expect(tree.focusedPaneID == left)
}

@Test func nestedClosePromotesSibling() {
    let root = PaneID()
    let sibling = PaneID()
    let nested = PaneID()
    var tree = PaneTree(initialPane: root)
    #expect(tree.split(paneID: root, axis: .vertical, newPane: sibling) == true)
    #expect(tree.split(paneID: sibling, axis: .horizontal, newPane: nested) == true)
    _ = tree.close(paneID: nested)
    #expect(tree.paneIDs().count == 2)
}