import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

private let runner = GitRunner.shared

/// "Trash" is a folder beside the repository.
private func maker(_ repo: PracticeRepository) -> ChangeMaker {
    ChangeMaker(runner: runner, trash: { url in
        let place = URL(fileURLWithPath: repo.main + "/../trash-" + UUID().uuidString + "-" + url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: place)
        return place
    })
}

private func changes(_ repo: PracticeRepository) async throws -> ChangeList {
    try #require(await runner.changes(in: repo.main)).changes
}

@Test func stagesUnstagesAndCommitsOnlyWhatIsStaged() async throws {
    let repo = try await PracticeRepository(), maker = maker(repo)
    try repo.write("a.txt", "one\nTWO\nthree\n")
    try repo.write("*.txt", "star\n")
    let star = try #require(try await changes(repo).unstaged.first { $0.path == "*.txt" })
    #expect(await maker.stage([star], in: repo.main) == nil)
    var now = try await changes(repo)
    #expect(now.staged.map(\.path) == ["*.txt"] && now.unstaged.map(\.path) == ["a.txt"], "A star in a name is no pattern")
    #expect(await maker.unstage(now.staged, in: repo.main) == nil)
    #expect(try await changes(repo).staged.isEmpty)
    #expect(await maker.stage([star], in: repo.main) == nil)
    now = try await changes(repo)
    #expect(await maker.commit(now, message: "Add star\n\n# not a comment", in: repo.main) == nil)
    #expect(try await repo.git("log", "-1", "--format=%B") == "Add star\n\n# not a comment")
    #expect(try await changes(repo).unstaged.map(\.path) == ["a.txt"])
}

@Test func unstagingWorksBeforeTheFirstCommitAndForRenames() async throws {
    let repo = try await PracticeRepository(), maker = maker(repo)
    try await repo.git("mv", "a.txt", "b.txt")
    let renamed = try await changes(repo).staged
    #expect(renamed.map(\.change) == [.renamed])
    #expect(await maker.unstage(renamed, in: repo.main) == nil)
    #expect(try await changes(repo).staged.isEmpty)
    let empty = repo.main + "/empty"
    try await repo.git("init", "-q", empty)
    try repo.write("x.txt", "x\n", in: empty)
    let new = try #require(await runner.changes(in: empty)).changes
    #expect(await maker.stage(new.unstaged, in: empty) == nil)
    let staged = try #require(await runner.changes(in: empty)).changes
    #expect(staged.staged.map(\.path) == ["x.txt"])
    #expect(await maker.unstage(staged.staged, in: empty) == nil)
}

@Test func commitOfOldFilesIsRefused() async throws {
    let repo = try await PracticeRepository(), maker = maker(repo)
    try repo.write("a.txt", "x\n")
    let shown = try await changes(repo)
    try repo.write("later.txt", "an agent wrote this\n")
    let before = try await repo.git("rev-parse", "HEAD")
    #expect(await maker.commit(shown, message: "x", in: repo.main) == ChangeMaker.lookAgain)
    #expect(try await repo.git("rev-parse", "HEAD") == before)
}

@Test func failingHookKeepsFilesUnstaged() async throws {
    let repo = try await PracticeRepository(), maker = maker(repo)
    try repo.hook("pre-commit", "echo lint says no >&2; exit 1")
    try repo.write("a.txt", "x\n")
    let shown = try await changes(repo)
    #expect(await maker.commit(shown, message: "x", in: repo.main) == "lint says no")
    #expect(try await changes(repo) == shown)
}

@Test func discardGoesToTheTrashAndKeepsTheStagedPart() async throws {
    let repo = try await PracticeRepository(), maker = maker(repo)
    try repo.write("a.txt", "staged\n")
    try await repo.git("add", "a.txt")
    try repo.write("a.txt", "not staged\n")
    try repo.write("new.txt", "new\n")
    for file in try await changes(repo).unstaged { #expect(await maker.discard(file, in: repo.main) == nil) }
    #expect(try String(contentsOfFile: repo.main + "/a.txt", encoding: .utf8) == "staged\n")
    #expect(!repo.exists(repo.main + "/new.txt"))
    let trash = try FileManager.default.contentsOfDirectory(atPath: repo.main + "/..").filter { $0.hasPrefix("trash-") }
    #expect(trash.count == 2)
    #expect(try await changes(repo).staged.map(\.path) == ["a.txt"])
}

@Test func discardWithoutTrashChangesNothing() async throws {
    let repo = try await PracticeRepository()
    let maker = ChangeMaker(runner: runner, trash: { _ in throw CocoaError(.fileWriteNoPermission) })
    try repo.write("a.txt", "mine\n")
    let file = try #require(try await changes(repo).unstaged.first)
    #expect(await maker.discard(file, in: repo.main) != nil)
    #expect(try String(contentsOfFile: repo.main + "/a.txt", encoding: .utf8) == "mine\n")
}

@Test func oneBlockIsStagedAndTakenOut() async throws {
    let repo = try await PracticeRepository(), maker = maker(repo)
    let lines = (1 ... 30).map { "line \($0)\r\n" }
    try repo.write("w.txt", lines.joined() + "end")
    try await repo.commit("long")
    var edited = lines
    edited[1] = "TWO\r\n"
    edited[27] = "ü 28\r\n"
    let text = edited.joined() + "END"
    try repo.write("w.txt", text)
    let loader = DiffLoader(runner: runner)
    let shown = try #require(await loader.load(worktree: repo.main, scope: .unstaged("w.txt")).files.first)
    #expect(shown.hunks.count == 2)
    #expect(await maker.stage(shown.hunks[1], of: "w.txt", staged: false, in: repo.main) == nil)
    let staged = try await repo.git("show", ":w.txt")
    #expect(staged.contains("line 2\r\n") && staged.contains("ü 28") && staged.hasSuffix("END"))
    #expect(await maker.stage(shown.hunks[1], of: "w.txt", staged: false, in: repo.main) == ChangeMaker.lookAgain)
    let inIndex = try #require(await loader.load(worktree: repo.main, scope: .staged("w.txt")).files.first)
    #expect(await maker.stage(inIndex.hunks[0], of: "w.txt", staged: true, in: repo.main) == nil)
    #expect(try await changes(repo).staged.isEmpty)
    #expect(try String(contentsOfFile: repo.main + "/w.txt", encoding: .utf8) == text)
}

@Test func undoKeepsTheFilesAndRefusesPushedCommits() async throws {
    let repo = try await PracticeRepository(), maker = maker(repo)
    try await repo.addRemote()
    #expect(try #require(await runner.log(in: repo.main)).first?.canUndo(isNewest: true) == false)
    try repo.write("a.txt", "x\n")
    try await repo.commit("mine")
    let log = try #require(await runner.log(in: repo.main))
    #expect(log.map(\.isLocal) == [true, false])
    #expect(await maker.undo(log[0], in: repo.main) == nil)
    #expect(try await changes(repo).staged.map(\.path) == ["a.txt"])
    #expect(await maker.undo(log[0], in: repo.main) == ChangeMaker.lookAgain)
}

@Test func publishPushAndPull() async throws {
    let repo = try await PracticeRepository(), maker = maker(repo)
    try await repo.addRemote()
    func sync() async throws -> SyncStep? {
        SyncStep.find(status: await runner.status(in: repo.main), remotes: await runner.remotes(in: repo.main))
    }
    #expect(try await sync() == .publish(remote: "origin"))
    #expect(await maker.push("develop", to: "origin", in: repo.main) == nil)
    #expect(try await sync() == .upToDate(remote: "origin"))
    try repo.write("a.txt", "x\n")
    let new = try await repo.commit("two")
    #expect(try await sync() == .push(1, remote: "origin"))
    #expect(await maker.push("develop", to: "origin", in: repo.main) == nil)
    #expect(try await repo.git("rev-parse", "origin/develop") == new)
    try await repo.git("reset", "-q", "--hard", "HEAD~1")
    #expect(try await sync() == .pull(1, remote: "origin"))
    #expect(await maker.pull("develop", from: "origin", in: repo.main) == nil)
    #expect(try await repo.git("rev-parse", "HEAD") == new)
    try await repo.git("reset", "-q", "--hard", "HEAD~1")
    try repo.write("b.txt", "x\n")
    let own = try await repo.commit("other")
    #expect(await maker.push("develop", to: "origin", in: repo.main) != nil, "Never over the work of others")
    #expect(await maker.pull("develop", from: "origin", in: repo.main) != nil)
    #expect(try await repo.git("rev-parse", "HEAD") == own)
}

@Test func switchingNeverOverwritesEdits() async throws {
    let repo = try await PracticeRepository(), maker = maker(repo)
    #expect(await maker.switchTo("feature/x", isNew: true, in: repo.main) == nil)
    try repo.write("a.txt", "feature\n")
    try await repo.commit("feature")
    #expect(await maker.switchTo("trunk", isNew: false, in: repo.main) == nil)
    try repo.write("a.txt", "open edit\n")
    #expect(await maker.switchTo("feature/x", isNew: false, in: repo.main) != nil)
    #expect(try String(contentsOfFile: repo.main + "/a.txt", encoding: .utf8) == "open edit\n")
    #expect(await maker.switchTo("--discard-changes", isNew: false, in: repo.main) != nil)
    #expect(await runner.localBranches(in: repo.main).sorted() == ["feature/x", "trunk"])
}

@Test func commitScopeShowsOneCommit() async throws {
    let repo = try await PracticeRepository()
    let first = try await repo.git("rev-parse", "HEAD")
    try repo.write("b.txt", "x\n")
    let second = try await repo.commit("two")
    try repo.write("open.txt", "x\n")
    let loader = DiffLoader(runner: runner)
    #expect(await loader.load(worktree: repo.main, scope: .commit(second)).files.map(\.path) == ["b.txt"])
    #expect(await loader.load(worktree: repo.main, scope: .commit(first)).files.map(\.path) == [".gitignore", "a.txt"])
}
