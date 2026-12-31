import AgentCore
import Foundation

struct MergeRequest: Equatable {
    /// The commit on screen. This is what gets merged, not the branch.
    var commit: String
    var branch: String?
    var worktree: String
    var main: String
    var targetBranch: String
}

struct MergeOutcome: Equatable {
    var succeeded: Bool
    var message: String
    var worktreeRemoved = false
}

/// The five merge steps. Nothing runs until the UI calls `merge` after a click.
@MainActor
final class MergeController {
    struct Agents {
        var inWorktree: Bool
        var inMain: Bool
    }

    struct Cleanup {
        /// The ignored files that the sheet named. Others are not deleted.
        var namedFiles: [String]
        /// By something that the sheet did not name.
        var inUse: () -> Bool
        /// Closes the tabs that the sheet named. Runs only after the merge, when nothing else keeps the worktree.
        var closeTabs: () -> Void = {}
    }

    private let runner: GitRunner
    private let remover: WorktreeRemover

    init(runner: GitRunner) {
        self.runner = runner
        remover = WorktreeRemover(runner: runner)
    }

    /// Reads Git now. The sheet and the merge itself use the same answers.
    func input(for request: MergeRequest, agents: Agents, testsPassed: Bool?) async -> MergeInput {
        let worktree = await runner.status(in: request.worktree)
        let main = await runner.status(in: request.main)
        var test = MergeTreeResult.unknown
        var newer = 0
        if let target = main.commit {
            test = await runner.mergeTest(target: target, commit: request.commit, in: request.main)
            newer = await runner.commitCount(from: request.commit, to: target, in: request.main) ?? 0
        }
        let remote = await runner.remoteBranches(in: request.main)
        return MergeInput(
            agentWorkingInWorktree: agents.inWorktree, agentWorkingInMain: agents.inMain,
            worktreeClean: worktree.kind == .unknown ? nil : worktree.isClean,
            conflict: test.conflict, conflictFiles: test.files, mainHasBranch: main.branch != nil || main.kind == .unknown,
            mainClean: main.hasChangedFiles.map { !$0 }, mergeInProgress: main.kind == .mergeInProgress,
            testsPassedForThisCommit: testsPassed, mainHasNewerCommits: newer,
            shownCommit: request.commit, worktreeCommit: worktree.commit, targetBranch: request.targetBranch,
            targetIsShared: remote?.isShared(request.targetBranch) == true
        )
    }

    func merge(_ request: MergeRequest, agents: Agents, cleanup: Cleanup?) async -> MergeOutcome {
        let checks = MergeRule.checks(await input(for: request, agents: agents, testsPassed: nil))
        if let blocked = checks.first(where: { $0.verdict == .block }) {
            return MergeOutcome(succeeded: false, message: "Nothing was merged. \(blocked.detail)")
        }
        // The sheet named this branch. Another one may be open in the main folder by now.
        guard await runner.status(in: request.main).branch == request.targetBranch,
              let before = await runner.head(in: request.main)
        else {
            return MergeOutcome(succeeded: false, message: "Nothing was merged. The main folder has another branch now.")
        }
        let name = request.branch ?? String(request.commit.prefix(GitLimits.shortCommitLength))
        let result = await runner.run(
            ["merge", "--no-ff", "-m", "Merge \(name)", request.commit],
            in: request.main, reading: false, timeout: GitLimits.mergeTimeout
        )
        guard result.exitCode == 0 else { return await failed(request, result: result) }
        guard await runner.line(["rev-parse", "HEAD^2"], in: request.main) == request.commit else {
            return MergeOutcome(succeeded: false, message: "Git made no merge commit for the commit on screen.")
        }
        var outcome = MergeOutcome(
            succeeded: true,
            message: "Merged into \(request.targetBranch). To undo, go back to \(before.prefix(GitLimits.shortCommitLength))."
        )
        if let cleanup { await clean(request, cleanup, outcome: &outcome) }
        Log.git.info("merge finished removed=\(outcome.worktreeRemoved, privacy: .public)")
        return outcome
    }

    private func clean(_ request: MergeRequest, _ cleanup: Cleanup, outcome: inout MergeOutcome) async {
        let check = await remover.check(request.worktree, main: request.main, inUse: cleanup.inUse())
        guard check.allowed else {
            outcome.message += " " + (check.reason ?? "The worktree stays.")
            return
        }
        guard Set(check.ignoredFiles).isSubset(of: cleanup.namedFiles) else {
            outcome.message += " The worktree stays, because it has new files that are not in Git."
            return
        }
        cleanup.closeTabs()
        let problem = await remover.remove(request.worktree, main: request.main, keepsBranch: check.keepsBranch)
        outcome.worktreeRemoved = !GitPaths.exists(request.worktree)
        if let problem { outcome.message += " " + problem }
    }

    private func failed(_ request: MergeRequest, result: GitResult) async -> MergeOutcome {
        if await runner.mergeHead(in: request.main) == request.commit {
            _ = await runner.run(["merge", "--abort"], in: request.main, reading: false, timeout: GitLimits.mergeTimeout)
        }
        var message = result.timedOut ? "The merge took too long and was stopped." : "The merge failed. " + result.message
        let status = await runner.status(in: request.main)
        if status.hasChangedFiles != false || status.kind == .mergeInProgress {
            message += " The main folder is not clean."
        }
        Log.git.error("merge failed exit=\(result.exitCode, privacy: .public)")
        return MergeOutcome(succeeded: false, message: message)
    }
}
