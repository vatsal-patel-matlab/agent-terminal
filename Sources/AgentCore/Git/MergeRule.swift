import Foundation

public struct MergeCheck: Equatable, Sendable {
    public enum Verdict: Equatable, Sendable { case pass, warn, block }

    public var title: String
    public var detail: String
    public var verdict: Verdict
    public var offer: MergeOffer?

    public init(title: String, detail: String, verdict: Verdict, offer: MergeOffer?) {
        self.title = title
        self.detail = detail
        self.verdict = verdict
        self.offer = offer
    }
}

/// What the sheet can do about a check that did not pass.
public enum MergeOffer: Equatable, Sendable {
    case askToCommit
    case askToMergeIn(branch: String)
    case openMainFolder

    public var title: String {
        switch self {
        case .askToCommit: return "Ask Claude to commit"
        case .askToMergeIn(let branch): return "Ask Claude to update from \(branch)"
        case .openMainFolder: return "Open main folder in a tab ↗"
        }
    }

    /// The prompt for Claude, if the offer is one.
    public var prompt: String? {
        switch self {
        case .askToCommit: return "Commit your work"
        case .askToMergeIn(let branch): return "Merge \(branch) into this branch"
        case .openMainFolder: return nil
        }
    }
}

public struct MergeInput: Equatable, Sendable {
    public var agentWorkingInWorktree: Bool
    public var agentWorkingInMain: Bool
    public var worktreeClean: Bool?
    public var conflict: Bool?
    public var conflictFiles: [String]
    public var mainHasBranch: Bool
    public var mainClean: Bool?
    public var mergeInProgress: Bool
    public var testsPassedForThisCommit: Bool?
    public var mainHasNewerCommits: Int
    public var shownCommit: String
    public var worktreeCommit: String?
    /// The branch open in the main folder. It is not always called main.
    public var targetBranch: String
    /// The team's branch, or the branch of an environment.
    public var targetIsShared: Bool

    public init(
        agentWorkingInWorktree: Bool, agentWorkingInMain: Bool, worktreeClean: Bool?,
        conflict: Bool?, conflictFiles: [String], mainHasBranch: Bool, mainClean: Bool?,
        mergeInProgress: Bool, testsPassedForThisCommit: Bool?, mainHasNewerCommits: Int,
        shownCommit: String, worktreeCommit: String?, targetBranch: String = "main",
        targetIsShared: Bool = false
    ) {
        self.agentWorkingInWorktree = agentWorkingInWorktree
        self.agentWorkingInMain = agentWorkingInMain
        self.worktreeClean = worktreeClean
        self.conflict = conflict
        self.conflictFiles = conflictFiles
        self.mainHasBranch = mainHasBranch
        self.mainClean = mainClean
        self.mergeInProgress = mergeInProgress
        self.testsPassedForThisCommit = testsPassedForThisCommit
        self.mainHasNewerCommits = mainHasNewerCommits
        self.shownCommit = shownCommit
        self.worktreeCommit = worktreeCommit
        self.targetBranch = targetBranch
        self.targetIsShared = targetIsShared
    }
}

public enum MergeRule {
    public static func checks(_ input: MergeInput) -> [MergeCheck] {
        [
            sharedCheck(input),
            agentCheck(input),
            commitMovedCheck(input),
            worktreeCleanCheck(input),
            conflictCheck(input),
            mainCheck(input),
            testsCheck(input),
            newerMainCheck(input),
        ]
    }

    public static func canMerge(_ checks: [MergeCheck]) -> Bool {
        !checks.contains { $0.verdict == .block }
    }

    public static func buttonTitle(testsPassed: Bool) -> String {
        testsPassed ? "Merge" : "Merge without tests"
    }

    private static func sharedCheck(_ input: MergeInput) -> MergeCheck {
        let title = "\(input.targetBranch) can be merged into on this Mac"
        guard input.targetIsShared else { return MergeCheck(title: title, detail: "Ready", verdict: .pass, offer: nil) }
        return MergeCheck(
            title: title, detail: "\(input.targetBranch) is a shared branch. Use a pull request.", verdict: .block, offer: nil
        )
    }

    private static func agentCheck(_ input: MergeInput) -> MergeCheck {
        if input.agentWorkingInWorktree || input.agentWorkingInMain {
            return MergeCheck(
                title: "No agent is working",
                detail: "Wait until Claude has finished in the worktree and in the main folder.",
                verdict: .block, offer: nil
            )
        }
        return MergeCheck(title: "No agent is working", detail: "Ready", verdict: .pass, offer: nil)
    }

    private static func commitMovedCheck(_ input: MergeInput) -> MergeCheck {
        if input.shownCommit.isEmpty || input.worktreeCommit != input.shownCommit {
            return MergeCheck(
                title: "The commit on screen is still the branch",
                detail: "The branch moved. Look at the changes again.",
                verdict: .block, offer: nil
            )
        }
        return MergeCheck(
            title: "The commit on screen is still the branch",
            detail: short(input.shownCommit), verdict: .pass, offer: nil
        )
    }

    private static func worktreeCleanCheck(_ input: MergeInput) -> MergeCheck {
        guard let clean = input.worktreeClean else {
            return MergeCheck(
                title: "Everything is committed",
                detail: "Git did not answer.",
                verdict: .block, offer: nil
            )
        }
        if !clean {
            return MergeCheck(
                title: "Everything is committed",
                detail: "The worktree has changed or new files.",
                verdict: .block, offer: .askToCommit
            )
        }
        return MergeCheck(title: "Everything is committed", detail: "Clean", verdict: .pass, offer: nil)
    }

    private static func conflictCheck(_ input: MergeInput) -> MergeCheck {
        guard let conflict = input.conflict else {
            return MergeCheck(
                title: "No conflicts",
                detail: "Git did not answer.",
                verdict: .block, offer: nil
            )
        }
        if conflict {
            let files = input.conflictFiles.joined(separator: ", ")
            let detail = files.isEmpty ? "The commits do not merge cleanly." : files
            return MergeCheck(
                title: "No conflicts", detail: detail, verdict: .block,
                offer: .askToMergeIn(branch: input.targetBranch)
            )
        }
        return MergeCheck(title: "No conflicts", detail: "Clean", verdict: .pass, offer: nil)
    }

    private static func mainCheck(_ input: MergeInput) -> MergeCheck {
        if !input.mainHasBranch {
            return MergeCheck(
                title: "Main folder is ready",
                detail: "The main folder has no branch.",
                verdict: .block, offer: .openMainFolder
            )
        }
        if input.mergeInProgress {
            return MergeCheck(
                title: "Main folder is ready",
                detail: "A merge is already in progress.",
                verdict: .block, offer: .openMainFolder
            )
        }
        guard let clean = input.mainClean else {
            return MergeCheck(
                title: "Main folder is ready",
                detail: "Git did not answer.",
                verdict: .block, offer: .openMainFolder
            )
        }
        if !clean {
            return MergeCheck(
                title: "Main folder is ready",
                detail: "Your main folder has uncommitted files. Commit or stash them first.",
                verdict: .block, offer: .openMainFolder
            )
        }
        return MergeCheck(title: "Main folder is ready", detail: "Clean", verdict: .pass, offer: nil)
    }

    private static func testsCheck(_ input: MergeInput) -> MergeCheck {
        if input.testsPassedForThisCommit == true {
            return MergeCheck(title: "Tests", detail: "Passed for this commit", verdict: .pass, offer: nil)
        }
        let detail = input.testsPassedForThisCommit == false
            ? "Tests did not pass for this commit."
            : "Tests have not passed for this commit."
        return MergeCheck(title: "Tests", detail: detail, verdict: .warn, offer: nil)
    }

    private static func newerMainCheck(_ input: MergeInput) -> MergeCheck {
        let title = "\(input.targetBranch) has no newer commits"
        if input.mainHasNewerCommits > 0 {
            let count = input.mainHasNewerCommits
            let noun = count == 1 ? "commit" : "commits"
            return MergeCheck(
                title: title,
                detail: "Tests ran without \(count) newer \(noun) on \(input.targetBranch).",
                verdict: .warn, offer: .askToMergeIn(branch: input.targetBranch)
            )
        }
        return MergeCheck(title: title, detail: "Up to date", verdict: .pass, offer: nil)
    }

    private static func short(_ commit: String) -> String {
        String(commit.prefix(GitLimits.shortCommitLength))
    }
}
