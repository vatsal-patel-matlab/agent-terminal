import Foundation

/// Shared Git limits. The same numbers are used by the runner, parsers and loaders.
public enum GitLimits {
    public static let maxOutputBytes = 10 * 1024 * 1024
    public static let defaultTimeout: TimeInterval = 10
    public static let mergeTimeout: TimeInterval = 120
    public static let testTimeout: TimeInterval = 15 * 60
    public static let startCommandTimeout: TimeInterval = 30
    public static let startCommandPoll: TimeInterval = 0.1
    public static let refreshInterval: TimeInterval = 5
    public static let claudeStartTimeout: TimeInterval = 60
    public static let promptRetryInterval: TimeInterval = 0.25
    public static let hookRefreshGap: TimeInterval = 1
    public static let foldAfterChangedLines = 2000
    public static let shownCommits = 50
    public static let minimumGitMajor = 2
    public static let minimumGitMinor = 38
    public static let shortCommitLength = 7
    public static let worktreeFolder = ".claude/worktrees"
    public static let worktreeBranchPrefix = "worktree-"
}
