import AgentCore
import Foundation

/// Commits, pushes and opens the pull request of one phone session. The app does it, never Claude.
/// Claude can write in the worktree, so nothing there may choose what Git runs.
struct PhonePullRequest: Sendable {
    /// What decides which programs Git starts and where a push goes, as it was before Claude started.
    struct Seal: Equatable, Sendable {
        var gitFile: Data
        var config: String
        var remote: String?
        var address: String?
    }

    struct File: Equatable, Sendable {
        var path: String
        var change: String
        var added: Int?
        var removed: Int?
    }

    /// What the phone shows. The change list stays here, so exactly that gets committed.
    struct Preview: Sendable {
        let stamp = UUID().uuidString
        var files: [File]
        var branch: String
        var target: String
        var title: String
        var text: String
        var changes: ChangeList
    }

    static let maxTitle = 200
    static let maxText = 20_000
    private static let gitFileLimit = 4096
    private static let changedConfig = "The Git settings of this session changed since it started, so nothing was sent. Look at it on the Mac."

    /// No Git hooks and nothing from submodules. A push sends the one branch and nothing beside it.
    private let runner = GitRunner(like: .shared, settings: [
        "-c", "core.hooksPath=/dev/null", "-c", "diff.ignoreSubmodules=all", "-c", "submodule.recurse=false",
        "-c", "push.recurseSubmodules=no", "-c", "push.followTags=false",
    ])

    // MARK: Seal

    func seal(of worktree: String) async -> Seal? {
        guard let gitFile = Self.gitFile(of: worktree) else { return nil }
        let result = await runner.run(["config", "--list", "--show-scope", "-z"], in: worktree, reading: true)
        guard result.exitCode == 0, !result.truncated, let config = Self.configHash(result.stdout) else { return nil }
        guard let remote = await runner.remoteBranches(in: worktree)?.remote else {
            return Seal(gitFile: gitFile, config: config)
        }
        let addresses = await runner.run(["remote", "get-url", "--push", "--all", remote], in: worktree, reading: true)
        let lines = GitPaths.lines(addresses.stdout)
        // More than one address would push to every one of them.
        let address = addresses.exitCode == 0 && lines.count == 1 ? lines.first : nil
        return Seal(gitFile: gitFile, config: config, remote: remote, address: address)
    }

    /// Nil when nothing changed. The file comes first: it names the folder whose settings Git obeys.
    private func brokenSeal(_ session: PhoneSessions.Session) async -> PhoneProblem? {
        guard Self.gitFile(of: session.worktree) == session.gitSeal.gitFile, await seal(of: session.worktree) == session.gitSeal
        else { return PhoneProblem(text: Self.changedConfig) }
        return nil
    }

    private static func gitFile(of worktree: String) -> Data? {
        let path = (worktree as NSString).appendingPathComponent(".git")
        // Does not follow a link, so a link is not a regular file here.
        guard let facts = try? FileManager.default.attributesOfItem(atPath: path),
              facts[.type] as? FileAttributeType == .typeRegular,
              let size = facts[.size] as? Int, size <= gitFileLimit
        else { return nil }
        return FileManager.default.contents(atPath: path)
    }

    /// Records come in pairs: the scope, then the name and value. A push writes `branch.` entries by itself.
    private static func configHash(_ output: Data) -> String? {
        let records = GitNUL.recordsKeepingEmpty(in: output)
        guard !records.isEmpty, records.count.isMultiple(of: 2) else { return nil }
        let kept = stride(from: 0, to: records.count, by: 2)
            .filter { !records[$0 + 1].hasPrefix("branch.") }
            .map { records[$0] + "\0" + records[$0 + 1] }
        return PhoneSecret.hash(kept.joined(separator: "\0"))
    }

    // MARK: Looking

    /// Files that are not committed yet. Nil when Git did not answer or may not be asked.
    func openFiles(of session: PhoneSessions.Session) async -> [File]? {
        guard Self.gitFile(of: session.worktree) == session.gitSeal.gitFile else { return nil }
        guard let changes = await runner.changes(in: session.worktree)?.changes else { return nil }
        return (changes.conflicts + changes.staged + changes.unstaged).map(Self.file)
    }

    func preview(of session: PhoneSessions.Session) async -> Result<Preview, PhoneProblem> {
        if let problem = await brokenSeal(session) { return .failure(problem) }
        let remote: RemoteBranches
        switch await sendableRemote(session) {
        case .failure(let problem): return .failure(problem)
        case .success(let found): remote = found
        }
        guard let target = remote.usualTarget else {
            return .failure(PhoneProblem(text: "The project has no main branch on GitHub to send this to."))
        }
        guard let changes = await runner.changes(in: session.worktree)?.changes,
              let committed = await committedFiles(session, remote: remote, target: target)
        else { return .failure(.gitDidNotAnswer) }
        guard changes.conflicts.isEmpty else { return .failure(PhoneProblem(text: "Solve the conflicts first.")) }
        // The same choice as the commit makes.
        let open = changes.staged.isEmpty ? changes.unstaged : changes.staged
        guard !open.isEmpty || !committed.isEmpty else { return .failure(PhoneProblem(text: "There is nothing to send yet.")) }
        let openPaths = Set(open.map(\.path))
        let files = open.map(Self.file) + committed.filter { !openPaths.contains($0) }.map { File(path: $0, change: "Committed") }
        return .success(Preview(
            files: files, branch: session.branch, target: target, title: session.title, text: session.task, changes: changes
        ))
    }

    /// Paths of commits that GitHub does not have in the target, or in the branch once it has a pull request.
    private func committedFiles(_ session: PhoneSessions.Session, remote: RemoteBranches, target: String) async -> [String]? {
        let base = session.pullRequest == nil ? target : session.branch
        let range = "refs/remotes/\(remote.remote)/\(base)...HEAD"
        let result = await runner.run(["diff", "--name-only", "--no-renames", "-z", range, "--"], in: session.worktree, reading: true)
        guard result.exitCode == 0, !result.truncated else { return nil }
        return GitNUL.records(in: result.stdout)
    }

    /// The remote, when the open branch is the session's own and may be pushed there.
    private func sendableRemote(_ session: PhoneSessions.Session) async -> Result<RemoteBranches, PhoneProblem> {
        guard let remote = await runner.remoteBranches(in: session.worktree), remote.remote == session.gitSeal.remote,
              Self.repository(of: session) != nil
        else { return .failure(PhoneProblem(text: "This project has no repository on github.com that a pull request can go to.")) }
        let status = await runner.status(in: session.worktree)
        guard status.kind == .ready, status.branch == session.branch, !remote.isShared(session.branch) else {
            return .failure(PhoneProblem(text: "This session is not on its own branch now. Look at it on the Mac."))
        }
        return .success(remote)
    }

    private static func repository(of session: PhoneSessions.Session) -> String? {
        session.gitSeal.address.flatMap(GitHubCLI.repository)
    }

    private static func file(_ file: ChangedFile) -> File {
        File(path: file.path, change: file.change.word, added: file.added, removed: file.removed)
    }

    // MARK: Sending

    /// Only after a tap on this exact preview. Answers with the address of the pull request.
    func make(_ shown: Preview, title: String, text: String, for session: PhoneSessions.Session) async -> Result<String, PhoneProblem> {
        let title = PromptRule.cleaned(title).trimmingCharacters(in: .whitespacesAndNewlines)
        let text = PromptRule.cleaned(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= Self.maxTitle, !title.contains("\n"), text.count <= Self.maxText else {
            return .failure(PhoneProblem(text: "Write a title on one line, and a shorter text."))
        }
        if let problem = await brokenSeal(session) { return .failure(problem) }
        if case .failure(let problem) = await sendableRemote(session) { return .failure(problem) }
        let message = text.isEmpty ? title : "\(title)\n\n\(text)"
        if let problem = await commit(shown.changes, message: message, in: session.worktree) { return .failure(problem) }
        // Again, because a commit can take a while, and this is the last moment before something leaves the Mac.
        if let problem = await brokenSeal(session) { return .failure(problem) }
        if case .failure(let problem) = await sendableRemote(session) { return .failure(problem) }
        guard let remote = session.gitSeal.remote, let repository = Self.repository(of: session) else { return .failure(.gitDidNotAnswer) }
        if let problem = await ChangeMaker(runner: runner).push(session.branch, to: remote, in: session.worktree) {
            return .failure(PhoneProblem(text: "The push did not work. " + problem))
        }
        Log.phone.info("branch pushed session=\(session.id.uuidString.prefix(4), privacy: .public)")
        if let made = session.pullRequest { return .success(made) }
        return await GitHubCLI.makePullRequest(
            repository: repository, branch: session.branch, target: shown.target, title: title, text: text
        )
    }

    /// Without open files there may still be commits to push. That is fine only when the phone saw no open files.
    private func commit(_ shown: ChangeList, message: String, in worktree: String) async -> PhoneProblem? {
        if shown.isEmpty {
            guard let now = await runner.changes(in: worktree)?.changes else { return .gitDidNotAnswer }
            return now.isEmpty ? nil : PhoneProblem(text: ChangeMaker.lookAgain)
        }
        return await ChangeMaker(runner: runner).commit(shown, message: message, in: worktree).map(PhoneProblem.init(text:))
    }
}
