import Foundation

/// A Claude conversation that can be opened again.
public struct SavedSession: Codable, Equatable, Sendable {
    /// A real UUID and not text, because it is typed in a shell later.
    public var id: UUID
    /// The folder of its Claude account. Nil when it is not known.
    public var claudeFolder: String?
    /// The agent task that it works on.
    public var taskID: UUID?

    public init(id: UUID, claudeFolder: String? = nil, taskID: UUID? = nil) {
        self.id = id
        self.claudeFolder = claudeFolder
        self.taskID = taskID
    }

    /// The saved file can contain anything, and this goes into a command.
    public var usableClaudeFolder: String? {
        claudeFolder.flatMap { folder in
            folder.hasPrefix("/") && !folder.contains(where: \.isNewline) && PromptRule.cleaned(folder) == folder ? folder : nil
        }
    }
}

/// What is kept of one terminal. Never its text, and never what was typed in it.
public struct SavedPane: Codable, Equatable, Sendable {
    private static let titleLimit = 200

    public var folder: String
    public var title: String?
    /// Only what the user wrote when saving a layout.
    public var command: String?
    public var session: SavedSession?

    public init(folder: String, title: String? = nil, command: String? = nil, session: SavedSession? = nil) {
        self.folder = folder
        self.title = title
        self.command = command
        self.session = session
    }

    /// Nil when there is nothing to run.
    public var startCommand: String? {
        let text = PromptRule.cleaned(command ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    var shownTitle: String {
        String((title ?? "").prefix(Self.titleLimit))
    }
}

/// A terminal that was made from a saved one.
public struct OpenedPane: Equatable, Sendable {
    public let id: PaneID
    public let saved: SavedPane
}

/// The splits of one tab group. Saved layouts and the tabs of the last time both use it.
public indirect enum SavedPaneTree: Codable, Equatable, Sendable {
    case pane(SavedPane)
    case split(axis: SplitAxis, ratio: Double, first: SavedPaneTree, second: SavedPaneTree)

    /// Each pane is a shell, so a strange file must not start thousands.
    public static let maxPanes = 100

    public init(_ node: PaneTreeNode, pane: (PaneID) -> SavedPane) {
        switch node {
        case .leaf(let id):
            self = .pane(pane(id))
        case .branch(let axis, let ratio, let first, let second):
            self = .split(axis: axis, ratio: ratio, first: Self(first, pane: pane), second: Self(second, pane: pane))
        }
    }

    public var paneCount: Int {
        switch self {
        case .pane: return 1
        case .split(_, _, let first, let second): return first.paneCount + second.paneCount
        }
    }

    /// New panes in the same arrangement, in tab bar order. Nil when there are too many.
    public func opened() -> (group: PaneTree, panes: [OpenedPane])? {
        guard paneCount <= Self.maxPanes else { return nil }
        var panes: [OpenedPane] = []
        return (PaneTree(root: node(adding: &panes)), panes)
    }

    private func node(adding panes: inout [OpenedPane]) -> PaneTreeNode {
        switch self {
        case .pane(let saved):
            let pane = OpenedPane(id: PaneID(), saved: saved)
            panes.append(pane)
            return .leaf(pane.id)
        case .split(let axis, let ratio, let first, let second):
            return .branch(
                axis: axis, ratio: PaneTree.usableRatio(ratio),
                first: first.node(adding: &panes), second: second.node(adding: &panes)
            )
        }
    }
}

public struct SavedLayout: SavedItem, Equatable {
    public static let fileName = "layouts.json"

    public var name: String
    public var tree: SavedPaneTree

    public init(name: String, tree: SavedPaneTree) {
        self.name = name
        self.tree = tree
    }
}
