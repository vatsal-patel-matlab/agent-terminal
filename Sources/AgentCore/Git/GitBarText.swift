import Foundation

/// Status to the words on the Git bar and in VoiceOver.
public enum GitBarText {
    /// Worth a line of its own, also when space is short.
    public static func isImportant(status: GitStatus?, sharedWith: String?) -> Bool {
        sharedWith?.isEmpty == false || status?.kind == .mergeInProgress || status?.conflictedFiles.isEmpty == false
    }

    public static func line(status: GitStatus, commitsAhead: Int, sharedWith: String?) -> String {
        var parts = [stateOrBranch(status)]
        parts.append(contentsOf: countParts(status: status, commitsAhead: commitsAhead, spoken: false))
        if let sharedWith, !sharedWith.isEmpty {
            parts.append(sharedWith)
        }
        return parts.filter { !$0.isEmpty }.joined(separator: "  ")
    }

    public static func spoken(status: GitStatus, commitsAhead: Int, sharedWith: String?) -> String {
        var parts: [String] = []
        switch status.kind {
        case .unknown:
            parts.append("Git did not answer")
        case .mergeInProgress:
            parts.append("Merge in progress")
        case .noCommits:
            parts.append("No commits yet")
        case .noBranch:
            parts.append(noBranchWords(status))
        case .ready:
            let name = displayBranch(status.branch)
            parts.append(name.isEmpty ? "Branch" : "Branch \(name)")
            parts.append(contentsOf: countParts(status: status, commitsAhead: commitsAhead, spoken: true))
        }
        if let sharedWith, !sharedWith.isEmpty {
            parts.append(sharedWith)
        }
        return parts.joined(separator: ", ")
    }

    public static func displayBranch(_ branch: String?) -> String {
        guard let branch, !branch.isEmpty else { return "" }
        if isClaudeWorktreeBranch(branch) {
            return String(branch.dropFirst(GitLimits.worktreeBranchPrefix.count))
        }
        return branch
    }

    public static func isClaudeWorktreeBranch(_ branch: String?) -> Bool {
        guard let branch else { return false }
        return branch.hasPrefix(GitLimits.worktreeBranchPrefix)
            && branch.count > GitLimits.worktreeBranchPrefix.count
    }

    public static func stateOrBranch(_ status: GitStatus) -> String {
        switch status.kind {
        case .unknown: return "Git did not answer"
        case .mergeInProgress: return "Merge in progress"
        case .noCommits: return "No commits yet"
        case .noBranch: return noBranchWords(status)
        case .ready: return displayBranch(status.branch)
        }
    }

    private static func noBranchWords(_ status: GitStatus) -> String {
        let short = shortCommit(status.commit)
        return short.isEmpty ? "No branch" : "No branch (\(short))"
    }

    private static func countParts(status: GitStatus, commitsAhead: Int, spoken: Bool) -> [String] {
        guard status.kind == .ready || status.kind == .noBranch else { return [] }
        var parts: [String] = []
        if status.changedCount > 0 { parts.append("\(status.changedCount) changed") }
        if status.newCount > 0 { parts.append("\(status.newCount) new") }
        if commitsAhead > 0 {
            parts.append(commitsAhead == 1 ? "1 commit" : "\(commitsAhead) commits")
        }
        if parts.isEmpty, status.isClean {
            parts.append(spoken ? "no changes" : "No changes")
        }
        return parts
    }

    private static func shortCommit(_ commit: String?) -> String {
        guard let commit, commit.count >= GitLimits.shortCommitLength else { return commit ?? "" }
        return String(commit.prefix(GitLimits.shortCommitLength))
    }
}
