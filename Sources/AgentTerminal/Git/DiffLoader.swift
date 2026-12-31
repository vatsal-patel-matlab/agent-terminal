import AgentCore
import Foundation

/// What a review shows, and the state of the files at that moment.
struct DiffLoad: Equatable {
    var branch: String?
    var target: String?
    var files: [DiffFile] = []
    var tooLarge = false
    /// Git did not answer. This must not look like "no changes".
    var failed = false
    var stamp: ReviewStamp?
}

/// Changes when a commit, a changed file or its content changes.
struct ReviewStamp: Equatable {
    var head: String?
    var target: String?
    var files: [String: [String]]
}

/// Loads the diff of one worktree against the branch in the main folder.
final class DiffLoader: Sendable {
    /// Git's own id for "no files at all", to compare with before the first commit.
    private static let emptyTree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

    private let runner: GitRunner

    init(runner: GitRunner) {
        self.runner = runner
    }

    func load(worktree: String, scope: ReviewScope) async -> DiffLoad {
        // First the stamp: a file that changes during the load then shows as changed.
        let stamp = await stamp(worktree: worktree)
        let listed = await runner.worktrees(in: worktree)
        var load = DiffLoad(
            branch: listed?.first { $0.path == worktree }?.branch, target: listed?.first?.branch, stamp: stamp
        )
        guard let stamp, let base = await base(stamp, scope: scope, target: load.target, in: worktree) else {
            load.failed = true
            return load
        }
        await fill(&load, from: base, in: worktree)
        return load
    }

    func stamp(worktree: String) async -> ReviewStamp? {
        let status = await runner.status(in: worktree)
        guard status.kind != .unknown else { return nil }
        let main = await runner.worktrees(in: worktree)?.first
        var files: [String: [String]] = [:]
        for file in status.changedFiles {
            let values = attributes(of: file, in: worktree)
            files[file] = [String(describing: values?[.modificationDate]), String(describing: values?[.size])]
        }
        return ReviewStamp(head: status.commit, target: main?.head, files: files)
    }

    /// The common commit with the target or its remote version, whichever is closer.
    /// Otherwise other people's commits look like Claude's when the local target is behind.
    func closestBase(commit: String, target: String, targetBranch: String?, in directory: String) async -> String? {
        guard let local = await runner.line(["merge-base", commit, target], in: directory) else { return nil }
        guard let targetBranch,
              let upstream = await runner.line(
                  ["for-each-ref", "--format=%(upstream)", "refs/heads/" + targetBranch], in: directory
              ),
              let remote = await runner.line(["merge-base", commit, upstream], in: directory)
        else { return local }
        let newer = await runner.run(["merge-base", "--is-ancestor", local, remote], in: directory, reading: true)
        return newer.exitCode == 0 ? remote : local
    }

    private func base(_ stamp: ReviewStamp, scope: ReviewScope, target: String?, in worktree: String) async -> String? {
        guard let head = stamp.head else { return Self.emptyTree }
        switch scope {
        case .notCommitted:
            return head
        case .allChanges:
            guard let commit = stamp.target else { return nil }
            return await closestBase(commit: head, target: commit, targetBranch: target, in: worktree)
        }
    }

    private func fill(_ load: inout DiffLoad, from base: String, in worktree: String) async {
        let diff = await runner.run(["diff", base], in: worktree, reading: true)
        let listed = await runner.run(
            ["ls-files", "--others", "--exclude-standard", "-z"], in: worktree, reading: true
        )
        guard diff.exitCode == 0, listed.exitCode == 0 else {
            load.failed = true
            return
        }
        // A path that ends with a slash is another repository inside this one.
        let newFiles = GitNUL.records(in: listed.stdout).filter { !$0.hasSuffix("/") }
        let bytes = newFiles.reduce(diff.stdout.count) { $0 + (size(of: $1, in: worktree) ?? 0) }
        if diff.truncated || listed.truncated || bytes > GitLimits.maxOutputBytes {
            let names = await runner.run(["diff", "--name-status", "--no-renames", "-z", base], in: worktree, reading: true)
            load.tooLarge = true
            load.files = DiffParser.fileList(names.stdout)
                + newFiles.map { DiffParser.newFile(path: $0, content: Data()) }
            return
        }
        load.files = DiffParser.parse(String(decoding: diff.stdout, as: UTF8.self))
            + newFiles.map { DiffParser.newFile(path: $0, content: content(of: $0, in: worktree)) }
        for index in load.files.indices where load.files[index].isBinary {
            load.files[index].byteSize = size(of: load.files[index].path, in: worktree)
        }
    }

    /// A link is shown as the path it points to, as Git does. It is not followed.
    private func content(of file: String, in worktree: String) -> Data {
        let path = (worktree as NSString).appendingPathComponent(file)
        if let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path) {
            return Data(destination.utf8)
        }
        return FileManager.default.contents(atPath: path) ?? Data()
    }

    private func size(of file: String, in worktree: String) -> Int? {
        (attributes(of: file, in: worktree)?[.size] as? NSNumber)?.intValue
    }

    private func attributes(of file: String, in worktree: String) -> [FileAttributeKey: Any]? {
        try? FileManager.default.attributesOfItem(atPath: (worktree as NSString).appendingPathComponent(file))
    }
}
