import AgentCore
import Foundation

/// The questions that more than one part of the app asks Git. Nil always means "Git did not answer".
extension GitRunner {
    /// `everyFile` names the files inside new folders, and not only the folders.
    func status(in directory: String, everyFile: Bool = false) async -> GitStatus {
        let result = await run(
            ["status", "--porcelain=v2", "--branch", "--untracked-files=" + (everyFile ? "all" : "normal"), "-z"], in: directory, reading: true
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

    /// The status with every new file and with the line counts.
    func changes(in directory: String) async -> GitStatus? {
        var status = await status(in: directory, everyFile: true)
        guard status.kind != .unknown else { return nil }
        guard !status.changes.isEmpty else { return status }
        let staged = await run(["diff", "--cached", "--numstat", "-z"], in: directory, reading: true)
        let unstaged = await run(["diff", "--numstat", "-z"], in: directory, reading: true)
        status.changes.count(staged: staged.stdout, unstaged: unstaged.stdout)
        return status
    }

    func remotes(in directory: String) async -> [String] {
        GitPaths.lines(await run(["remote"], in: directory, reading: true).stdout)
    }

    /// The branch that was used last comes first.
    func localBranches(in directory: String) async -> [String] {
        let refs = await run(
            ["for-each-ref", "--sort=-committerdate", "--format=%(refname:short)", "refs/heads"], in: directory, reading: true
        )
        return GitPaths.lines(refs.stdout)
    }

    /// The newest commits. Nil when Git did not answer.
    func log(in directory: String) async -> [CommitEntry]? {
        guard await head(in: directory) != nil else { return [] }
        let limit = "--max-count=\(GitLimits.shownCommits)"
        let log = await run(["log", limit, "-z", "--format=" + CommitLog.format], in: directory, reading: true)
        let local = await run(["rev-list", limit, "HEAD", "--not", "--remotes"], in: directory, reading: true)
        guard log.exitCode == 0, local.exitCode == 0 else { return nil }
        return CommitLog.parse(log.stdout, local: Set(GitPaths.lines(local.stdout)))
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

    /// Nil without a remote branch. Reads what the last fetch saw, and does not use the network.
    func remoteBranches(in directory: String) async -> RemoteBranches? {
        let refs = await run(["for-each-ref", "--format=" + RemoteBranches.format, "refs/remotes"], in: directory, reading: true)
        guard refs.exitCode == 0, !refs.truncated else { return nil }
        return RemoteBranches.parse(String(decoding: refs.stdout, as: UTF8.self).split(separator: "\n").map(String.init))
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
