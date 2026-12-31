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

/// The remote branch that a pull request is compared with.
struct DiffBase: Equatable {
    var branch: String
    var remote: String
    var commit: String

    /// The name that Git and Claude know, such as `origin/develop`.
    var remoteName: String { "\(remote)/\(branch)" }
}

struct WorktreeSnapshot: Equatable {
    var info: WorktreeInfo
    var way: BranchWay
    /// Nil when the work is compared with the project folder.
    var base: DiffBase?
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
