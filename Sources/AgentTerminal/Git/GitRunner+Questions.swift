import AgentCore
import Foundation

/// The questions that more than one part of the app asks Git. Nil always means "Git did not answer".
extension GitRunner {
    func status(in directory: String) async -> GitStatus {
        let result = await run(
            ["status", "--porcelain=v2", "--branch", "--untracked-files=normal", "-z"], in: directory, reading: true
        )
        guard result.exitCode == 0, !result.truncated else {
            Log.git.error("status failed exit=\(result.exitCode, privacy: .public)")
            return .unknown
        }
        var status = GitStatus.parse(result.stdout)
        if status.kind != .unknown, await mergeHead(in: directory) != nil {
            status.kind = .mergeInProgress
        }
        return status
    }

    func head(in directory: String) async -> String? {
        await line(["rev-parse", "-q", "--verify", "HEAD"], in: directory)
    }

    func mergeHead(in directory: String) async -> String? {
        await line(["rev-parse", "-q", "--verify", "MERGE_HEAD"], in: directory)
    }

    func worktrees(in directory: String) async -> [WorktreeInfo]? {
        let result = await run(["worktree", "list", "--porcelain", "-z"], in: directory, reading: true)
        guard result.exitCode == 0 else { return nil }
        return WorktreeList.parse(result.stdout)
    }

    /// True when `commit` is already in `target`. Nil when Git did not answer.
    func isAncestor(_ commit: String, of target: String, in directory: String) async -> Bool? {
        let result = await run(["merge-base", "--is-ancestor", commit, target], in: directory, reading: true)
        if result.timedOut || result.truncated { return nil }
        if result.exitCode == 0 { return true }
        if result.exitCode == 1 { return false }
        return nil
    }

    /// True when work that was committed on `branch` is in `target`. A new branch has no commit of its own,
    /// so Git calls it an ancestor although nothing was merged. Only its reflog tells the difference.
    func hasMergedWork(of branch: String, commit: String, in target: String, directory: String) async -> Bool? {
        guard let isAncestor = await isAncestor(commit, of: target, in: directory) else { return nil }
        guard isAncestor else { return false }
        let log = await run(["reflog", "show", "--format=%gs", "refs/heads/\(branch)", "--"], in: directory, reading: true)
        guard log.exitCode == 0, !log.truncated else { return nil }
        return GitPaths.lines(log.stdout).contains { $0.hasPrefix("commit") || $0.hasPrefix("cherry-pick") }
    }

    /// Commits that `to` has and `from` does not.
    func commitCount(from: String, to: String, in directory: String) async -> Int? {
        await line(["rev-list", "--count", "\(from)..\(to)"], in: directory).flatMap(Int.init)
    }

    func mergeTest(target: String, commit: String, in directory: String) async -> MergeTreeResult {
        guard supportsMerge else { return .unknown }
        let result = await run(
            ["merge-tree", "--write-tree", "--name-only", "-z", target, commit], in: directory, reading: true
        )
        return MergeTreeResult.parse(exitCode: result.exitCode, stdout: result.stdout, timedOut: result.timedOut)
    }

    /// Files such as `.env`. Git deletes them with the worktree and does not mention it.
    func ignoredFiles(in directory: String) async -> [String]? {
        let result = await run(["status", "--ignored", "--porcelain=v1", "-z"], in: directory, reading: true)
        guard result.exitCode == 0, !result.truncated else { return nil }
        let mark = "!! "
        return GitNUL.records(in: result.stdout).filter { $0.hasPrefix(mark) }.map { String($0.dropFirst(mark.count)) }
    }

    /// The first line of the answer.
    func line(_ arguments: [String], in directory: String) async -> String? {
        let result = await run(arguments, in: directory, reading: true)
        guard result.exitCode == 0 else { return nil }
        return GitPaths.firstLine(result.stdout)
    }
}
