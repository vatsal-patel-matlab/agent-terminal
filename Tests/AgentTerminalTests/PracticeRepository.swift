import Foundation
@testable import AgentTerminal

/// A real repository in a temporary folder, with one commit on `trunk`.
/// Its Git calls are `async` so that they do not hold the main thread for the other tests.
final class PracticeRepository {
    let main: String
    private let root: URL

    init() async throws {
        // Git answers with the real path, /private/var. Foundation shortens it to /var.
        let temporary = FileManager.default.temporaryDirectory.path
        root = URL(fileURLWithPath: temporary.hasPrefix("/var/") ? "/private" + temporary : temporary)
            .appendingPathComponent("agent-git-\(UUID().uuidString)")
        main = root.appendingPathComponent("repo").path
        try FileManager.default.createDirectory(atPath: main, withIntermediateDirectories: true)
        try await git("init", "-q", "-b", "trunk")
        try await git("config", "user.email", "t@t")
        try await git("config", "user.name", "t")
        try await git("config", "commit.gpgsign", "false")
        try write("a.txt", "one\ntwo\nthree\n")
        try write(".gitignore", ".env\n.claude/\n")
        try await commit("start")
    }

    deinit {
        do { try FileManager.default.removeItem(at: root) } catch { NSLog("temporary folder stays") }
    }

    /// A worktree as Claude Code makes it.
    func addWorktree(_ name: String) async throws -> String {
        let path = main + "/.claude/worktrees/" + name
        try await git("worktree", "add", "-q", "-b", "worktree-" + name, path)
        return path
    }

    /// A remote in a folder beside it, with `develop` open in the project.
    func addRemote() async throws {
        let path = root.appendingPathComponent("remote.git").path
        try await git("init", "-q", "--bare", path)
        try await git("checkout", "-q", "-b", "develop")
        try await git("remote", "add", "origin", path)
        try await git("push", "-q", "origin", "develop")
    }

    func write(_ file: String, _ text: String, in folder: String? = nil) throws {
        try text.write(toFile: (folder ?? main) + "/" + file, atomically: true, encoding: .utf8)
    }

    @discardableResult
    func commit(_ message: String, in folder: String? = nil) async throws -> String {
        try await git("add", "-A", in: folder)
        try await git("commit", "-q", "-m", message, in: folder)
        return try await git("rev-parse", "HEAD", in: folder)
    }

    func hook(_ name: String, _ script: String) throws {
        let path = main + "/.git/hooks/" + name
        try ("#!/bin/sh\n" + script + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
    }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

    @discardableResult
    func git(_ arguments: String..., in folder: String? = nil) async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git"] + arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder ?? main)
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
