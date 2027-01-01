import Foundation

/// What the sidebar needs to know about one pane to put it in its place.
public struct SidebarPane: Equatable, Sendable {
    public var pane: PaneID
    public var title: String
    /// The main folder of the repository, or the current folder outside Git.
    public var project: String
    public var projectName: String
    public var goal: String?
    /// Only for a worktree beside the main folder.
    public var worktree: String?
    public var worktreeName: String

    public init(
        pane: PaneID, title: String, project: String, projectName: String,
        goal: String? = nil, worktree: String? = nil, worktreeName: String = ""
    ) {
        self.pane = pane
        self.title = title
        self.project = project
        self.projectName = projectName
        self.goal = goal
        self.worktree = worktree
        self.worktreeName = worktreeName
    }
}

/// Projects, their tasks and their panes, each in the order of the tab bar.
/// Status is not in here. The view reads it from AgentStore.
public struct SidebarModel: Equatable, Sendable {
    public enum ID: Hashable, Sendable {
        case project(String)
        case goal(String, project: String)
        case worktree(String, project: String)
        case pane(PaneID)
    }

    public struct Node: Equatable, Sendable {
        public let id: ID
        public var title: String
        public var children: [Node] = []
        /// Every pane in it. A pane has only itself.
        public var panes: [PaneID]

        /// Nil for a project or a task.
        public var pane: PaneID? {
            if case .pane(let pane) = id { return pane }
            return nil
        }
    }

    public let projects: [Node]
    private let source: [SidebarPane]

    /// `panes` must be in tab order.
    public init(panes: [SidebarPane] = []) {
        var seen: Set<PaneID> = []
        source = panes.filter { seen.insert($0.pane).inserted }
        projects = Self.grouped(source, by: { .project($0.project) }, title: \.projectName)
            .map { project, panes in
                var project = project
                project.children = Self.tasks(of: panes)
                return project
            }
    }

    private static func tasks(of panes: [SidebarPane]) -> [Node] {
        grouped(panes, by: { taskID(of: $0) ?? .pane($0.pane) }, title: taskTitle).map { task, members in
            let panes = members.map { Node(id: .pane($0.pane), title: $0.title, panes: [$0.pane]) }
            // A task with the name of its only pane would say the same thing twice.
            if let only = panes.first, panes.count == 1,
               task.pane != nil || only.title.caseInsensitiveCompare(task.title) == .orderedSame { return only }
            var task = task
            task.children = panes
            return task
        }
    }

    /// A pane without a goal in the project folder itself has no task.
    private static func taskID(of pane: SidebarPane) -> ID? {
        if let goal = goal(of: pane) { return .goal(goal, project: pane.project) }
        return pane.worktree.map { .worktree($0, project: pane.project) }
    }

    private static func taskTitle(_ pane: SidebarPane) -> String {
        goal(of: pane) ?? pane.worktreeName
    }

    private static func goal(of pane: SidebarPane) -> String? {
        let goal = pane.goal?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return goal.isEmpty ? nil : goal
    }

    /// Groups come in the order of their first pane.
    private static func grouped(
        _ panes: [SidebarPane], by id: (SidebarPane) -> ID, title: (SidebarPane) -> String
    ) -> [(Node, [SidebarPane])] {
        var order: [ID] = []
        var members: [ID: [SidebarPane]] = [:]
        for pane in panes {
            let id = id(pane)
            if members[id] == nil { order.append(id) }
            members[id, default: []].append(pane)
        }
        return order.compactMap { id in
            guard let panes = members[id], let first = panes.first else { return nil }
            let title = title(first)
            return (Node(id: id, title: title.isEmpty ? fallbackTitle(id) : title, panes: panes.map(\.pane)), panes)
        }
    }

    private static func fallbackTitle(_ id: ID) -> String {
        if case .worktree(let path, _) = id { return (path as NSString).lastPathComponent }
        return DashboardModel.noProjectTitle
    }
}

// MARK: Dragging

extension SidebarModel {
    /// The workspace after `pane` was dragged to a gap among the rows beside it (0 is before the first).
    /// Nil when it cannot go there, or when the sidebar would not show exactly that.
    public func moving(_ pane: PaneID, toGap gap: Int, in parent: ID, of workspace: WorkspaceModel) -> WorkspaceModel? {
        guard let rows = children(of: parent), let from = rows.firstIndex(where: { $0.id == .pane(pane) }),
              (0 ... rows.count).contains(gap), gap != from, gap != from + 1
        else { return nil }
        var wanted = rows
        wanted.insert(wanted.remove(at: from), at: gap > from ? gap - 1 : gap)

        var moved = workspace
        let tabs = workspace.tabs
        let next = gap < rows.count ? rows[gap].panes.first.flatMap(tabs.firstIndex) : nil
        let last = rows.flatMap(\.panes).compactMap(tabs.firstIndex).max()
        if let tabGap = next ?? last.map({ $0 + 1 }) { moved.moveTab(pane, toGap: tabGap) }
        if shows(wanted, in: parent, moved, keepingSplitsOf: workspace, except: pane) { return moved }

        // The first pane of a project also holds the place of that project. Then the others go above it.
        guard gap > from else { return nil }
        moved = workspace
        for other in rows[(from + 1) ..< gap].flatMap(\.panes) {
            if let place = moved.tabs.firstIndex(of: pane) { moved.moveTab(other, toGap: place) }
        }
        moved.focus(pane)
        return shows(wanted, in: parent, moved, keepingSplitsOf: workspace, except: pane) ? moved : nil
    }

    private func children(of parent: ID) -> [Node]? {
        (projects + projects.flatMap(\.children)).first { $0.id == parent }?.children
    }

    private func shows(
        _ wanted: [Node], in parent: ID, _ moved: WorkspaceModel, keepingSplitsOf old: WorkspaceModel, except pane: PaneID
    ) -> Bool {
        func splits(_ workspace: WorkspaceModel) -> Set<[PaneID]> {
            Set(workspace.shownGroups(hiding: [pane]).filter { $0.count > 1 })
        }
        let known = Dictionary(uniqueKeysWithValues: source.map { ($0.pane, $0) })
        let after = SidebarModel(panes: moved.tabs.compactMap { known[$0] })
        return after.children(of: parent)?.map(\.id) == wanted.map(\.id)
            && after.projects.map(\.id) == projects.map(\.id) && splits(moved) == splits(old)
    }
}
