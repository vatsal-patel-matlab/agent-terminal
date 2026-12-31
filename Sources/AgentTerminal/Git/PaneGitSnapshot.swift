import AgentCore
import Foundation

struct PaneGitSnapshot: Equatable {
    var pane: PaneID
    var worktreePath: String
    var repositoryPath: String
    /// The first folder of the repository, never another worktree.
    var mainPath: String?
    var targetBranch: String?
    var status: GitStatus
    var commitsAhead: Int
}

struct WorktreeSnapshot: Equatable {
    var info: WorktreeInfo
    var status: GitStatus
    var commitsAhead: Int?
    var conflict: Bool?
    var conflictFiles: [String]
    /// Committed and uncommitted, compared with the target.
    var changedFiles: [String]
}

/// Two commits never change, so what Git says about them is asked once.
struct CommitPair: Hashable {
    var target: String
    var commit: String
}

struct CommitComparison {
    var ahead: Int?
    var test: MergeTreeResult
    var files: [String]
}
