import Foundation

public enum DashboardGrouping: String, Equatable, Sendable, CaseIterable {
    case status, project, goal

    public var title: String {
        switch self {
        case .status: return "Status"
        case .project: return "Project"
        case .goal: return "Goal"
        }
    }
}

public struct DashboardAgent: Equatable, Sendable {
    public var pane: PaneID
    public var status: AgentStatus
    public var isUnread: Bool
    public var name: String
    public var project: String
    public var goal: String?
    public var taskText: String?
    public var nowLine: String
    public var healthNote: String?
    public var turnsCompleted: Int
    public var worktree: String?
    /// Its tab is open, but Claude has not reported yet.
    public var isStarting: Bool

    public init(
        pane: PaneID, status: AgentStatus, isUnread: Bool = false, name: String, project: String,
        goal: String? = nil, taskText: String? = nil, nowLine: String = "", healthNote: String? = nil,
        turnsCompleted: Int = 0, worktree: String? = nil, isStarting: Bool = false
    ) {
        self.worktree = worktree
        self.isStarting = isStarting
        self.pane = pane
        self.status = status
        self.isUnread = isUnread
        self.name = name
        self.project = project
        self.goal = goal
        self.taskText = taskText
        self.nowLine = nowLine
        self.healthNote = healthNote
        self.turnsCompleted = turnsCompleted
    }
}

public struct DashboardTask: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var project: String
    public var goal: String?
    public var text: String
    public var waitLine: String
    /// It ran before, and its tab is closed.
    public var isStopped: Bool
    public var worktree: String?

    public init(
        id: UUID, name: String, project: String, goal: String?, text: String, waitLine: String,
        isStopped: Bool = false, worktree: String? = nil
    ) {
        self.worktree = worktree
        self.isStopped = isStopped
        self.id = id
        self.name = name
        self.project = project
        self.goal = goal
        self.text = text
        self.waitLine = waitLine
    }
}

/// A worktree in which no agent works.
public struct DashboardWorktree: Equatable, Sendable {
    public var path: String
    public var name: String
    public var project: String
    public var line: String

    public init(path: String, name: String, project: String, line: String) {
        self.path = path
        self.name = name
        self.project = project
        self.line = line
    }
}

/// Sections, order, the now line and the buttons. Status is read from AgentStore.
public struct DashboardModel: Equatable, Sendable {
    public static let emptyMessage = "Write a task and an agent starts on it."
    public static let noGoalTitle = "No goal"
    public static let noProjectTitle = "No project"

    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var pane: PaneID?
        public var taskID: UUID?
        public var name: String
        public var project: String
        public var nowLine: String
        public var taskText: String?
        public var waitLine: String?
        public var status: AgentStatus
        /// The folder of its work. A row without agent and task is only this worktree.
        public var worktree: String?
    }

    public struct Section: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var countText: String
        public var finishedLine: String?
        public var rows: [Row]
    }

    public var grouping: DashboardGrouping
    public var sections: [Section]
    public var isEmpty: Bool { sections.isEmpty }
    public var emptyMessage: String { Self.emptyMessage }

    /// Agents come longest in their status first. Project and Goal use `tabOrder` instead,
    /// so a row stays in its place when its status changes.
    public init(
        agents: [DashboardAgent], tasks: [DashboardTask] = [], worktrees: [DashboardWorktree] = [],
        tabOrder: [PaneID] = [], grouping: DashboardGrouping = .status
    ) {
        self.grouping = grouping
        let visible = agents.filter { $0.status != .noAgent || $0.isStarting }
        let inTabOrder = Self.sorted(visible, by: tabOrder)
        switch grouping {
        case .status:
            sections = Self.statusSections(visible, tasks: tasks)
        case .project:
            sections = Self.grouped(
                inTabOrder, tasks: tasks,
                key: { $0.project.isEmpty ? Self.noProjectTitle : $0.project },
                taskKey: { $0.project.isEmpty ? Self.noProjectTitle : $0.project }
            )
        case .goal:
            sections = Self.grouped(
                inTabOrder, tasks: tasks,
                key: { Self.goalTitle($0.goal) },
                taskKey: { Self.goalTitle($0.goal) }
            )
        }
        guard !worktrees.isEmpty else { return }
        sections.append(Section(
            id: Self.noAgentTitle, title: Self.noAgentTitle, countText: "\(worktrees.count)", finishedLine: nil,
            rows: worktrees.map(Self.worktreeRow)
        ))
    }

    /// The same rows as `sections`, each where it was in `old`. New rows come last in their section.
    public func sections(inOrderOf old: [Section]) -> [Section] {
        var left = Dictionary(sections.flatMap(\.rows).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var kept = old.map { section in
            var section = section
            section.rows = section.rows.compactMap { left.removeValue(forKey: $0.id) }
            return section
        }
        for section in sections {
            let added = section.rows.filter { left[$0.id] != nil }
            if let index = kept.firstIndex(where: { $0.id == section.id }) {
                kept[index].rows += added
                kept[index].finishedLine = section.finishedLine
            } else if !added.isEmpty {
                var section = section
                section.rows = added
                kept.append(section)
            }
        }
        return kept.filter { !$0.rows.isEmpty }.map { section in
            var section = section
            section.countText = section.finishedLine ?? "\(section.rows.count)"
            return section
        }
    }

    public static let needsYouTitle = "Needs you"
    public static let workingTitle = "Working"
    public static let finishedTitle = "Finished"
    public static let noAgentTitle = "Worktrees without an agent"

    public static func isFinished(status: AgentStatus, turnsCompleted: Int) -> Bool {
        sectionTitle(status: status, turnsCompleted: turnsCompleted) == finishedTitle
    }

    public static func sectionTitle(status: AgentStatus, turnsCompleted: Int) -> String? {
        switch status {
        case .waitingPermission, .askingQuestion, .failed:
            return needsYouTitle
        case .working:
            return workingTitle
        case .done:
            return finishedTitle
        case .ready:
            return turnsCompleted > 0 ? finishedTitle : workingTitle
        case .noAgent:
            return nil
        }
    }

    private static func statusSections(_ agents: [DashboardAgent], tasks: [DashboardTask]) -> [Section] {
        let titles = [needsYouTitle, workingTitle, "Waiting to start", "Stopped", finishedTitle]
        return titles.compactMap { title in
            let rows: [Row]
            if title == "Waiting to start" {
                rows = tasks.filter { !$0.isStopped }.map(taskRow)
            } else if title == "Stopped" {
                rows = tasks.filter(\.isStopped).map(taskRow)
            } else {
                rows = ordered(agents.filter {
                    ($0.isStarting ? workingTitle : sectionTitle(status: $0.status, turnsCompleted: $0.turnsCompleted)) == title
                })
                    .map(agentRow)
            }
            guard !rows.isEmpty else { return nil }
            return Section(id: title, title: title, countText: "\(rows.count)", finishedLine: nil, rows: rows)
        }
    }

    private static func grouped(
        _ agents: [DashboardAgent], tasks: [DashboardTask],
        key: (DashboardAgent) -> String, taskKey: (DashboardTask) -> String
    ) -> [Section] {
        var names: [String] = []
        for agent in agents {
            let name = key(agent)
            if !names.contains(name) { names.append(name) }
        }
        for task in tasks {
            let name = taskKey(task)
            if !names.contains(name) { names.append(name) }
        }
        return names.compactMap { name in
            let groupAgents = agents.filter { key($0) == name }
            let groupTasks = tasks.filter { taskKey($0) == name }
            let rows = groupAgents.map(agentRow) + groupTasks.map(taskRow)
            guard !rows.isEmpty else { return nil }
            let finished = groupAgents.filter { isFinished(status: $0.status, turnsCompleted: $0.turnsCompleted) }.count
            let line = "\(finished) of \(groupAgents.count + groupTasks.count) finished"
            return Section(id: name, title: name, countText: line, finishedLine: line, rows: rows)
        }
    }

    private static func sorted(_ agents: [DashboardAgent], by tabOrder: [PaneID]) -> [DashboardAgent] {
        let places = Dictionary(zip(tabOrder, tabOrder.indices), uniquingKeysWith: { first, _ in first })
        return agents.sorted { (places[$0.pane] ?? .max) < (places[$1.pane] ?? .max) }
    }

    /// Same order as AgentOverview: needs you, unread, working, the rest. Input is longest first.
    private static func ordered(_ agents: [DashboardAgent]) -> [DashboardAgent] {
        let overview = AgentOverview(agents.map { AgentSummary(pane: $0.pane, status: $0.status, isUnread: $0.isUnread) })
        var byPane: [PaneID: DashboardAgent] = [:]
        agents.forEach { byPane[$0.pane] = $0 }
        return overview.rows.compactMap { byPane[$0.pane] }
    }

    private static func agentRow(_ agent: DashboardAgent) -> Row {
        let note = agent.healthNote.flatMap { $0.isEmpty ? nil : $0 }
        let now = note ?? agent.nowLine
        return Row(
            id: agent.pane.rawValue.uuidString, pane: agent.pane, taskID: nil, name: agent.name,
            project: agent.project, nowLine: now.isEmpty ? (agent.status.displayText ?? "") : now,
            taskText: agent.taskText, waitLine: nil, status: agent.status, worktree: agent.worktree
        )
    }

    private static func worktreeRow(_ worktree: DashboardWorktree) -> Row {
        Row(
            id: worktree.path, pane: nil, taskID: nil, name: worktree.name, project: worktree.project,
            nowLine: worktree.line, taskText: nil, waitLine: nil, status: .noAgent, worktree: worktree.path
        )
    }

    private static func taskRow(_ task: DashboardTask) -> Row {
        Row(
            id: task.id.uuidString, pane: nil, taskID: task.id, name: task.name, project: task.project,
            nowLine: task.text, taskText: task.text, waitLine: task.waitLine, status: .noAgent, worktree: task.worktree
        )
    }

    private static func goalTitle(_ goal: String?) -> String {
        guard let goal, !goal.isEmpty else { return noGoalTitle }
        return goal
    }
}
