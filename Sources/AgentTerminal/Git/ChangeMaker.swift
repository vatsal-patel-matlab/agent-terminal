import AgentCore
import Foundation

/// Everything that changes a repository from the Changes page. Each call answers with the problem, or nil.
/// Every one of these is started by a click on that exact item.
struct ChangeMaker: Sendable {
    let runner: GitRunner
    /// Puts a file in the Trash and tells where it is. Tests must not fill the real one.
    var trash: @Sendable (URL) throws -> URL? = { url in
        var place: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &place)
        return place as URL?
    }

    static let lookAgain = "The files have changed since you looked. Check them and try again."
    /// So many paths fit on one command line, whatever their length.
    private static let pathsPerCall = 200

    // MARK: Staging

    func stage(_ files: [ChangedFile], in folder: String) async -> String? {
        await onPaths(files, ["add", "-A", "--"], in: folder)
    }

    func unstage(_ files: [ChangedFile], in folder: String) async -> String? {
        await onPaths(files, ["reset", "-q", "--"], in: folder)
    }

    /// Stages one block of a file, or takes it out again.
    func stage(_ hunk: DiffHunk, of path: String, staged: Bool, in folder: String) async -> String? {
        let diff = await runner.run(["diff"] + (staged ? ["--cached"] : []) + ["--", Self.literal(path)], in: folder, reading: true)
        guard diff.exitCode == 0, !diff.truncated, let patch = HunkPatch.cut(hunk, from: diff.stdout) else { return Self.lookAgain }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("agent-hunk-\(UUID().uuidString).patch")
        do {
            try patch.write(to: file, options: .atomic)
        } catch {
            Log.git.error("hunk could not be written")
            return "The change could not be prepared."
        }
        let result = await runner.run(
            ["apply", "--cached", "--whitespace=nowarn"] + (staged ? ["--reverse"] : []) + [file.path], in: folder, reading: false
        )
        do { try FileManager.default.removeItem(at: file) } catch { Log.git.error("temporary hunk stays") }
        return Self.problem(result)
    }

    // MARK: Discard

    /// The file goes to the Trash first, so nothing is lost. Then Git brings back the staged or committed one.
    func discard(_ file: ChangedFile, in folder: String) async -> String? {
        let url = URL(fileURLWithPath: folder).appendingPathComponent(file.path)
        var isFolder: ObjCBool = false
        guard !FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) || !isFolder.boolValue else {
            return "\(VisibleText.show(file.name)) is a folder with a repository of its own. Discard inside it."
        }
        var inTrash: URL?
        if (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil {
            do {
                inTrash = try trash(url)
            } catch {
                Log.git.error("discard: file could not go to the trash")
                return "\(VisibleText.show(file.name)) could not be moved to the Trash, so it was left alone."
            }
        }
        guard file.change != .untracked else { return nil }
        let result = await runner.run(["restore", "--worktree", "--", Self.literal(file.path)], in: folder, reading: false)
        guard let problem = Self.problem(result) else { return nil }
        if let inTrash, !FileManager.default.fileExists(atPath: url.path) {
            do { try FileManager.default.moveItem(at: inTrash, to: url) } catch { Log.git.error("discard: file stays in the trash") }
        }
        return problem
    }

    // MARK: Commit

    /// Commits what is on screen and nothing else.
    func commit(_ shown: ChangeList, message: String, in folder: String) async -> String? {
        guard let now = await runner.changes(in: folder)?.changes, now == shown else { return Self.lookAgain }
        let includesAll = shown.staged.isEmpty
        if includesAll, let problem = await stage(shown.unstaged, in: folder) { return problem }
        let result = await runner.run(["commit", "-q", "-m", message], in: folder, reading: false, timeout: GitLimits.mergeTimeout)
        guard let problem = Self.problem(result) else { return nil }
        // A Git hook said no. The files go back to how they were.
        if includesAll, let left = await unstage(shown.unstaged, in: folder) { return problem + "\n" + left }
        return problem
    }

    /// Takes the newest commit back. Its files stay, staged.
    func undo(_ commit: CommitEntry, in folder: String) async -> String? {
        guard commit.canUndo(isNewest: true), await runner.head(in: folder) == commit.id else { return Self.lookAgain }
        return Self.problem(await runner.run(["reset", "-q", "--soft", commit.parents[0]], in: folder, reading: false))
    }

    // MARK: Remote

    func push(_ branch: String, to remote: String, in folder: String) async -> String? {
        let arguments = GitSafety.pushArguments(branch: branch, remote: remote)
        return Self.problem(await runner.run(arguments, in: folder, reading: false, timeout: GitLimits.mergeTimeout))
    }

    func fetch(_ remote: String, in folder: String) async -> String? {
        Self.problem(await runner.run(["fetch", "-q", "--", remote], in: folder, reading: false, timeout: GitLimits.mergeTimeout))
    }

    /// Only forward, so there is never a merge that nobody asked for.
    func pull(_ branch: String, from remote: String, in folder: String) async -> String? {
        if let problem = await fetch(remote, in: folder) { return problem }
        return Self.problem(await runner.run(
            ["merge", "-q", "--ff-only", "refs/remotes/\(remote)/\(branch)"], in: folder, reading: false, timeout: GitLimits.mergeTimeout
        ))
    }

    // MARK: Branches

    /// Git refuses by itself when open edits would be overwritten.
    func switchTo(_ branch: String, isNew: Bool, in folder: String) async -> String? {
        guard !branch.hasPrefix("-") else { return "This is not a branch name." }
        return Self.problem(await runner.run(
            ["switch", "-q"] + (isNew ? ["--no-track", "-c", branch] : ["--no-guess", branch]), in: folder, reading: false
        ))
    }

    // MARK: Parts

    private func onPaths(_ files: [ChangedFile], _ command: [String], in folder: String) async -> String? {
        let paths = files.flatMap(\.allPaths).map(Self.literal)
        for start in stride(from: 0, to: paths.count, by: Self.pathsPerCall) {
            let part = paths[start ..< min(start + Self.pathsPerCall, paths.count)]
            if let problem = Self.problem(await runner.run(command + part, in: folder, reading: false)) { return problem }
        }
        return nil
    }

    /// A file called `*.txt` is one file and not a pattern.
    static func literal(_ path: String) -> String { ":(top,literal)" + path }

    private static func problem(_ result: GitResult) -> String? {
        if result.timedOut { return "Git took too long and was stopped." }
        guard result.exitCode != 0 else { return nil }
        return result.message.isEmpty ? "Git did not do it, and gave no reason." : result.message
    }
}
