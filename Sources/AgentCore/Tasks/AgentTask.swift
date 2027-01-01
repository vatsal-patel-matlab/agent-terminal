import Foundation

public enum TaskState: String, Equatable, Sendable, Codable {
    case waiting, starting, running, merged, stopped
}

public enum StartCondition: Equatable, Sendable, Codable {
    case now
    case afterMerged([UUID])
    case afterTests(UUID)

    public var waitsFor: [UUID] {
        switch self {
        case .now: return []
        case .afterMerged(let ids): return ids
        case .afterTests(let id): return [id]
        }
    }
}

/// One task. While it is running, status comes from AgentStore and Git.
public struct AgentTask: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var text: String
    public var projectFolder: String
    /// Off: Claude works in the project folder itself, and can still make a worktree when asked.
    public var usesWorktree: Bool
    /// Also the worktree name. The branch is `WorktreeName.branchName(for:)`.
    public var name: String
    public var goal: String
    public var start: StartCondition
    public var state: TaskState
    /// Set while the tab is open. Not saved.
    public var pane: PaneID?
    public var mergedAt: Date?
    public var stoppedReason: String?
    /// The Claude account it runs in. Nil for plain `claude`.
    public var claudeFolder: String?

    public init(
        id: UUID = UUID(),
        text: String,
        projectFolder: String,
        usesWorktree: Bool = true,
        name: String,
        goal: String = "",
        start: StartCondition = .now,
        state: TaskState = .waiting,
        pane: PaneID? = nil,
        mergedAt: Date? = nil,
        stoppedReason: String? = nil,
        claudeFolder: String? = nil
    ) {
        self.id = id
        self.text = text
        self.projectFolder = projectFolder
        self.usesWorktree = usesWorktree
        self.name = name
        self.goal = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        self.start = start
        self.state = state
        self.pane = pane
        self.mergedAt = mergedAt
        self.stoppedReason = stoppedReason
        self.claudeFolder = claudeFolder
    }

    /// Where the work is: the project folder, or where Claude Code puts the worktree of this name.
    public var worktreePath: String {
        guard usesWorktree else { return projectFolder }
        return "\(projectFolder)/\(GitLimits.worktreeFolder)/\(name)"
    }

    public var branchName: String {
        WorktreeName.branchName(for: name)
    }
}
