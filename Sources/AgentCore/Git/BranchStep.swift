import Foundation

/// The one thing that brings a branch closer to its goal.
public enum BranchAction: Equatable, Sendable {
    case commit
    /// The open branch is shared, so the work needs its own branch first.
    case commitToNewBranch
    case mergeIn(branch: String)
    case merge
    case pullRequest
    case startClaude
    case remove

    public var title: String {
        switch self {
        case .commit: return MergeOffer.askToCommit.title
        case .commitToNewBranch: return "Commit to a new branch…"
        case .mergeIn: return "Ask Claude to fix it"
        case .merge: return "Merge…"
        case .pullRequest: return "Pull request…"
        case .startClaude: return "Start Claude here"
        case .remove: return "Delete worktree…"
        }
    }

    /// What Claude is asked, when the action is a prompt.
    public var prompt: String? {
        switch self {
        case .commit: return MergeOffer.askToCommit.prompt
        case .mergeIn(let branch): return MergeOffer.askToMergeIn(branch: branch).prompt
        case .commitToNewBranch, .merge, .pullRequest, .startClaude, .remove: return nil
        }
    }
}

/// How far the work of a branch is, in words, and what comes next.
public struct BranchStep: Equatable, Sendable {
    public enum Progress: Int, Sendable { case nothing, changed, committed, merged }

    /// One stop on the way, with the real branch name.
    public struct Station: Equatable, Sendable {
        public var title: String
        public var isDone: Bool
    }

    public var text: String
    public var action: BranchAction?
    /// Nil when Git did not answer.
    public var progress: Progress?
    public var stations: [Station] = []

    public init(text: String, action: BranchAction?, progress: Progress?, stations: [Station] = []) {
        self.text = text
        self.action = action
        self.progress = progress
        self.stations = stations
    }

    /// `conflictBranch` is what Claude merges in to solve a conflict, such as `origin/develop`.
    public static func next(
        state: WorktreeState, changed: Int, commits: Int, conflictFiles: [String], way: BranchWay,
        conflictBranch: String? = nil, hasAgent: Bool, canRemove: Bool, isMerged: Bool = false
    ) -> BranchStep {
        let progress: Progress = changed > 0 ? .changed : commits > 0 ? .committed : .nothing
        /// Only a running Claude can be asked.
        func ask(_ action: BranchAction) -> BranchAction { hasAgent ? action : .startClaude }
        func step(_ text: String, _ action: BranchAction?, _ progress: Progress = progress) -> BranchStep {
            BranchStep(
                text: text, action: action, progress: progress,
                stations: stations(way, progress: progress, changed: changed, commits: commits)
            )
        }
        let target = way.goal?.branch ?? "the main folder"
        switch state {
        case .unknown:
            return BranchStep(text: "Git did not answer", action: nil, progress: nil)
        case .working:
            return step("Claude is working", nil)
        case .needsYou:
            return step("Needs your answer", nil)
        case .conflict:
            let count = conflictFiles.count
            let files = count == 0 ? "" : count == 1 ? " in 1 file" : " in \(count) files"
            return step("Conflicts with \(target)\(files)", ask(.mergeIn(branch: conflictBranch ?? target)))
        case .notCommitted:
            let files = changed == 1 ? "1 changed file is" : "\(changed) changed files are"
            return step("\(files) not committed yet", ask(way.isShared ? .commitToNewBranch : .commit))
        case .ready:
            return ready(way, commits: commits, step: step)
        case .nothingToMerge:
            return step(
                isMerged ? "Merged into \(target)" : "No new work yet", canRemove ? .remove : nil,
                isMerged ? .merged : progress
            )
        }
    }

    private static func ready(
        _ way: BranchWay, commits: Int, step: (String, BranchAction?, Progress) -> BranchStep
    ) -> BranchStep {
        let noun = commits == 1 ? "1 commit" : "\(commits) commits"
        switch way.goal {
        case .merge(let branch): return step("\(noun) ready to merge into \(branch)", .merge, .committed)
        case .pullRequest(let branch) where !way.isShared:
            return step("\(noun) ready for a pull request into \(branch)", .pullRequest, .committed)
        case .pullRequest, nil: return step("\(noun) on \(way.branch ?? "no branch")", nil, .committed)
        }
    }

    private static func stations(_ way: BranchWay, progress: Progress, changed: Int, commits: Int) -> [Station] {
        let isCommitted = progress.rawValue >= Progress.committed.rawValue
        let isMerged = progress == .merged
        var result = [Station(
            title: changed > 0 ? (changed == 1 ? "1 changed file" : "\(changed) changed files") : isCommitted ? "Changed" : "No changes yet",
            isDone: progress != .nothing
        )]
        if way.isShared {
            result.append(Station(title: "Commit to a new branch", isDone: false))
        } else {
            let branch = way.branch ?? "no branch"
            let count = commits == 0 ? "Committed" : commits == 1 ? "1 commit" : "\(commits) commits"
            result.append(Station(title: isCommitted ? "\(count) on \(branch)" : "Commit to \(branch)", isDone: isCommitted))
        }
        switch way.goal {
        case .merge(let branch):
            result.append(Station(title: isMerged ? "Merged into \(branch)" : "Merge into \(branch)", isDone: isMerged))
        case .pullRequest(let branch):
            result.append(Station(title: "Pull request into \(branch)", isDone: false))
        case nil: break
        }
        return result
    }
}
