import AgentCore
import Foundation

/// Looks at one worktree and removes it. The only place that deletes a worktree or a branch.
struct WorktreeRemover {
    let runner: GitRunner

    /// Reads everything again, so an old screen cannot remove new work.
    func check(_ path: String, main: String, inUse: Bool) async -> RemovalCheck {
        let info = await info(path, main: main)
        let status = await runner.status(in: path)
        let ignored = await runner.ignoredFiles(in: path)
        var unmerged: Int?
        if let commit = status.commit {
            unmerged = await runner.commitCount(from: "HEAD", to: commit, in: main)
        }
        return RemovalRule.check(
            inUse: inUse, dirty: info == nil || status.kind == .unknown ? nil : !status.isClean,
            locked: info?.isLocked ?? true, ignoredFiles: ignored, unmergedCommits: unmerged != 0
        )
    }

    /// Nil when the folder, and the branch if it should go, are gone. Otherwise what is still there and why.
    func remove(_ path: String, main: String, keepsBranch: Bool) async -> String? {
        let branch = await info(path, main: main)?.branch
        // A folder with many packages takes longer than a normal question to Git.
        let removed = await runner.run(
            ["worktree", "remove", path], in: main, reading: false, timeout: GitLimits.mergeTimeout
        )
        guard removed.exitCode == 0 else {
            Log.git.error("worktree remove failed exit=\(removed.exitCode, privacy: .public)")
            return "Git did not remove the worktree. " + removed.message
        }
        Log.git.info("worktree removed")
        if keepsBranch { return "The folder is gone. The branch stays because it has unmerged commits." }
        guard let branch else { return nil }
        let deleted = await runner.run(["branch", "-d", branch], in: main, reading: false)
        return deleted.exitCode == 0 ? nil : "The folder is gone. The branch stays. " + deleted.message
    }

    private func info(_ path: String, main: String) async -> WorktreeInfo? {
        await runner.worktrees(in: main)?.first { $0.path == path && !$0.isMain }
    }
}
