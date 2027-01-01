import Foundation

public enum SplitAxis: String, Sendable, Codable, Equatable {
    case vertical
    case horizontal
}

public enum PaneTreeNode: Equatable, Sendable {
    case leaf(PaneID)
    indirect case branch(axis: SplitAxis, ratio: Double, first: PaneTreeNode, second: PaneTreeNode)

    public var firstPane: PaneID {
        switch self {
        case .leaf(let id): return id
        case .branch(_, _, let first, _): return first.firstPane
        }
    }

    /// Same panes in the same arrangement. Divider positions do not matter.
    public func hasSameShape(as other: PaneTreeNode) -> Bool {
        switch (self, other) {
        case (.leaf(let a), .leaf(let b)):
            return a == b
        case (.branch(let axisA, _, let firstA, let secondA), .branch(let axisB, _, let firstB, let secondB)):
            return axisA == axisB && firstA.hasSameShape(as: firstB) && secondA.hasSameShape(as: secondB)
        default:
            return false
        }
    }
}

public enum FocusDirection: Sendable, Equatable {
    case left, right, up, down

    public var axis: SplitAxis {
        self == .left || self == .right ? .vertical : .horizontal
    }

    /// Left and up come before the other pane.
    public var isLeading: Bool {
        self == .left || self == .up
    }

    /// `x` and `y` go from 0 to 1, starting at the top left.
    public static func nearestEdge(x: Double, y: Double) -> FocusDirection {
        let nearestX = min(x, 1 - x)
        let nearestY = min(y, 1 - y)
        if nearestX <= nearestY { return x < 0.5 ? .left : .right }
        return y < 0.5 ? .up : .down
    }
}

public enum ClosePaneOutcome: Equatable, Sendable {
    case focused(PaneID)
    case empty
}

public struct PaneTree: Equatable, Sendable {
    public private(set) var root: PaneTreeNode
    public private(set) var focusedPaneID: PaneID

    public init(initialPane: PaneID) {
        root = .leaf(initialPane)
        focusedPaneID = initialPane
    }

    init(root: PaneTreeNode) {
        self.root = root
        focusedPaneID = root.firstPane
    }

    public func paneIDs() -> [PaneID] {
        var ids: [PaneID] = []
        collectPaneIDs(node: root, into: &ids)
        return ids
    }

    private func collectPaneIDs(node: PaneTreeNode, into ids: inout [PaneID]) {
        switch node {
        case .leaf(let id):
            ids.append(id)
        case .branch(_, _, let first, let second):
            collectPaneIDs(node: first, into: &ids)
            collectPaneIDs(node: second, into: &ids)
        }
    }

    public mutating func setFocus(_ paneID: PaneID) -> Bool {
        guard contains(paneID: paneID) else { return false }
        focusedPaneID = paneID
        return true
    }

    public mutating func split(paneID: PaneID, axis: SplitAxis, newPane: PaneID, newPaneFirst: Bool = false) -> Bool {
        let replacement = PaneTreeNode.branch(
            axis: axis,
            ratio: 0.5,
            first: .leaf(newPaneFirst ? newPane : paneID),
            second: .leaf(newPaneFirst ? paneID : newPane)
        )
        guard replaceLeaf(paneID: paneID, in: &root, with: replacement) else {
            return false
        }
        focusedPaneID = newPane
        return true
    }

    public mutating func close(paneID: PaneID) -> ClosePaneOutcome {
        guard contains(paneID: paneID) else {
            return .focused(focusedPaneID)
        }
        if paneIDs().count == 1 {
            return .empty
        }
        guard let updated = remove(paneID: paneID, from: root) else {
            return .focused(focusedPaneID)
        }
        root = updated
        if !contains(paneID: focusedPaneID), let first = paneIDs().first {
            focusedPaneID = first
        }
        return .focused(focusedPaneID)
    }

    public mutating func moveFocus(direction: FocusDirection) -> Bool {
        guard let next = neighbor(of: focusedPaneID, direction: direction) else { return false }
        focusedPaneID = next
        return true
    }

    /// `paneID` is the first pane after the divider, which identifies one split.
    public mutating func updateRatio(splitBefore paneID: PaneID, ratio: Double) {
        root = withRatio(Self.usableRatio(ratio), splitBefore: paneID, in: root)
    }

    /// Both sides of a split stay large enough to see.
    static func usableRatio(_ ratio: Double) -> Double {
        ratio.isFinite ? min(0.9, max(0.1, ratio)) : 0.5
    }

    private func contains(paneID: PaneID) -> Bool {
        paneIDs().contains(paneID)
    }

    @discardableResult
    private func replaceLeaf(paneID: PaneID, in node: inout PaneTreeNode, with replacement: PaneTreeNode) -> Bool {
        switch node {
        case .leaf(let id):
            if id == paneID {
                node = replacement
                return true
            }
            return false
        case .branch(let axis, let ratio, var first, var second):
            if replaceLeaf(paneID: paneID, in: &first, with: replacement) {
                node = .branch(axis: axis, ratio: ratio, first: first, second: second)
                return true
            }
            if replaceLeaf(paneID: paneID, in: &second, with: replacement) {
                node = .branch(axis: axis, ratio: ratio, first: first, second: second)
                return true
            }
            return false
        }
    }

    private func remove(paneID: PaneID, from node: PaneTreeNode) -> PaneTreeNode? {
        switch node {
        case .leaf(let id):
            return id == paneID ? nil : node
        case .branch(let axis, let ratio, let first, let second):
            if containsInSubtree(paneID, node: first) {
                guard let updatedFirst = remove(paneID: paneID, from: first) else {
                    return second
                }
                return .branch(axis: axis, ratio: ratio, first: updatedFirst, second: second)
            }
            guard let updatedSecond = remove(paneID: paneID, from: second) else {
                return first
            }
            return .branch(axis: axis, ratio: ratio, first: first, second: updatedSecond)
        }
    }

    private func withRatio(_ newRatio: Double, splitBefore paneID: PaneID, in node: PaneTreeNode) -> PaneTreeNode {
        guard case .branch(let axis, let ratio, let first, let second) = node else { return node }
        return .branch(
            axis: axis,
            ratio: second.firstPane == paneID ? newRatio : ratio,
            first: withRatio(newRatio, splitBefore: paneID, in: first),
            second: withRatio(newRatio, splitBefore: paneID, in: second)
        )
    }

    private func containsInSubtree(_ paneID: PaneID, node: PaneTreeNode) -> Bool {
        switch node {
        case .leaf(let id):
            return id == paneID
        case .branch(_, _, let first, let second):
            return containsInSubtree(paneID, node: first) || containsInSubtree(paneID, node: second)
        }
    }

    private func neighbor(of paneID: PaneID, direction: FocusDirection) -> PaneID? {
        guard let path = path(to: paneID, from: root, prefix: []) else { return nil }
        for index in stride(from: path.count - 1, through: 0, by: -1) {
            let step = path[index]
            let canExit: Bool
            switch (step.axis, direction) {
            case (.vertical, .left): canExit = step.isSecond
            case (.vertical, .right): canExit = !step.isSecond
            case (.horizontal, .up): canExit = step.isSecond
            case (.horizontal, .down): canExit = !step.isSecond
            default: canExit = false
            }
            if canExit {
                let sibling = step.isSecond ? step.siblingFirst : step.siblingSecond
                return extremeLeaf(in: sibling, direction: oppositeEntry(direction: direction))
            }
        }
        return nil
    }

    private func oppositeEntry(direction: FocusDirection) -> FocusDirection {
        switch direction {
        case .left: return .right
        case .right: return .left
        case .up: return .down
        case .down: return .up
        }
    }

    private func extremeLeaf(in node: PaneTreeNode, direction: FocusDirection) -> PaneID {
        switch node {
        case .leaf(let id):
            return id
        case .branch(let axis, _, let first, let second):
            switch direction {
            case .left:
                return extremeLeaf(in: first, direction: direction)
            case .right:
                return extremeLeaf(in: second, direction: direction)
            case .up:
                return extremeLeaf(in: axis == .horizontal ? first : first, direction: direction)
            case .down:
                return extremeLeaf(in: axis == .horizontal ? second : second, direction: direction)
            }
        }
    }

    private struct PathStep {
        let axis: SplitAxis
        let isSecond: Bool
        let siblingFirst: PaneTreeNode
        let siblingSecond: PaneTreeNode
    }

    private func path(to paneID: PaneID, from node: PaneTreeNode, prefix: [PathStep]) -> [PathStep]? {
        switch node {
        case .leaf(let id):
            return id == paneID ? prefix : nil
        case .branch(let axis, _, let first, let second):
            if let found = path(
                to: paneID,
                from: first,
                prefix: prefix + [PathStep(axis: axis, isSecond: false, siblingFirst: first, siblingSecond: second)]
            ) {
                return found
            }
            return path(
                to: paneID,
                from: second,
                prefix: prefix + [PathStep(axis: axis, isSecond: true, siblingFirst: first, siblingSecond: second)]
            )
        }
    }
}