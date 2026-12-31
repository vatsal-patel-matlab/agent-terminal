import AgentCore
import Foundation
import Testing

@Test func realGitStatusAndWorktreeListParse() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("agent-git-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try runGit(["init", "-q"], in: root)
    try runGit(["config", "user.email", "t@t"], in: root)
    try runGit(["config", "user.name", "t"], in: root)
    try "hello\n".write(to: root.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
    try runGit(["add", "a.txt"], in: root)
    try runGit(["commit", "-qm", "init"], in: root)
    try "changed\n".write(to: root.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
    try "new\n".write(to: root.appendingPathComponent("n.txt"), atomically: true, encoding: .utf8)
    try FileManager.default.createDirectory(
        at: root.appendingPathComponent("sub"), withIntermediateDirectories: true
    )
    let spaced = root.appendingPathComponent("file with spaces.txt")
    try "s\n".write(to: spaced, atomically: true, encoding: .utf8)
    try runGit(["add", "file with spaces.txt"], in: root)

    let statusData = try gitData(["status", "--porcelain=v2", "--branch", "-z"], in: root)
    let status = GitStatus.parse(statusData)
    #expect(status.kind == .ready)
    #expect(status.changedCount >= 1)
    #expect(status.newCount >= 1)
    #expect(status.changedFiles.contains("a.txt"))
    #expect(status.changedFiles.contains("n.txt"))
    #expect(status.changedFiles.contains("file with spaces.txt"))
    #expect(status.isClean == false)

    let listed = WorktreeList.parse(try gitData(["worktree", "list", "--porcelain", "-z"], in: root))
    #expect(listed?.count == 1)
    #expect(listed?.first?.isMain == true)
}

private func runGit(_ arguments: [String], in directory: URL) throws {
    _ = try gitData(arguments, in: directory)
}

private func gitData(_ arguments: [String], in directory: URL) throws -> Data {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/local/bin/git")
    process.arguments = arguments
    process.currentDirectoryURL = directory
    process.standardInput = FileHandle.nullDevice
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    return pipe.fileHandleForReading.readDataToEndOfFile()
}
