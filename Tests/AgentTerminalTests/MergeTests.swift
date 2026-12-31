import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

@MainActor
private struct MergeCase {
    let repo: PracticeRepository
    let tree: String
    var request: MergeRequest
    let controller = MergeController(runner: .shared)
    let idle = MergeController.Agents(inWorktree: false, inMain: false)

    init(text: String = "one\nTWO\nthree\n") async throws {
        repo = try await PracticeRepository()
        tree = try await repo.addWorktree("one")
        try repo.write("a.txt", text, in: tree)
        let commit = try await repo.commit("work", in: tree)
        request = MergeRequest(commit: commit, branch: "worktree-one", worktree: tree, main: repo.main, targetBranch: "trunk")
    }

    func merge(named: [String]? = nil, inUse: Bool = false) async -> MergeOutcome {
        await controller.merge(
            request, agents: idle, cleanup: named.map { files in .init(namedFiles: files, inUse: { inUse }) }
        )
    }

    var isMainClean: Bool {
        get async throws { try await repo.git("status", "--porcelain").isEmpty && !repo.exists(repo.main + "/.git/MERGE_HEAD") }
    }
}

@MainActor
@Test func mergesTheShownCommitAndCleansUp() async throws {
    let test = try await MergeCase()
    try test.repo.write("untracked.txt", "x\n")
    let outcome = await test.merge(named: [])
    #expect(outcome.succeeded && outcome.worktreeRemoved, "\(outcome.message)")
    #expect(try await test.repo.git("rev-parse", "HEAD^2") == test.request.commit)
    #expect(try await test.repo.git("log", "-1", "--format=%s") == "Merge worktree-one")
    #expect(!test.repo.exists(test.tree))
    #expect(try await test.repo.git("branch", "--list", "worktree-one").isEmpty)
}

@MainActor
@Test func ignoredFilesAreNamedBeforeTheyAreDeleted() async throws {
    let test = try await MergeCase()
    try test.repo.write(".env", "secret", in: test.tree)
    let outcome = await test.merge(named: [])
    #expect(outcome.succeeded && !outcome.worktreeRemoved)
    #expect(test.repo.exists(test.tree + "/.env"))
    let check = await WorktreeRemover(runner: .shared).check(test.tree, main: test.repo.main, inUse: false)
    #expect(check.allowed && check.ignoredFiles == [".env"] && !check.keepsBranch)
}

@MainActor
@Test func worktreeWithATabStays() async throws {
    let test = try await MergeCase()
    let outcome = await test.merge(named: [], inUse: true)
    #expect(outcome.succeeded && test.repo.exists(test.tree))
}

@MainActor
@Test func theNamedTabsCloseOnlyWhenTheWorktreeGoes() async throws {
    var closed = 0
    func cleanup(inUse: Bool = false) -> MergeController.Cleanup {
        .init(namedFiles: [], inUse: { inUse }, closeTabs: { closed += 1 })
    }
    let busy = try await MergeCase()
    _ = await busy.controller.merge(busy.request, agents: .init(inWorktree: true, inMain: false), cleanup: cleanup())
    #expect(closed == 0)
    _ = await busy.controller.merge(busy.request, agents: busy.idle, cleanup: cleanup(inUse: true))
    #expect(closed == 0)

    let files = try await MergeCase()
    try files.repo.write(".env", "secret", in: files.tree)
    _ = await files.controller.merge(files.request, agents: files.idle, cleanup: cleanup())
    #expect(closed == 0)

    let test = try await MergeCase()
    let outcome = await test.controller.merge(test.request, agents: test.idle, cleanup: cleanup())
    #expect(outcome.worktreeRemoved && closed == 1)
}

@MainActor
@Test func aMovedBranchIsNotMerged() async throws {
    let test = try await MergeCase()
    try test.repo.write("b.txt", "x\n", in: test.tree)
    try await test.repo.commit("more", in: test.tree)
    let before = try await test.repo.git("rev-parse", "HEAD")
    #expect(await !test.merge().succeeded)
    #expect(try await test.repo.git("rev-parse", "HEAD") == before)
}

@MainActor
@Test func conflictLeavesMainCleanAndKeepsTheWorktree() async throws {
    let test = try await MergeCase()
    try test.repo.write("a.txt", "one\nother\nthree\n")
    try await test.repo.commit("other")
    let input = await test.controller.input(for: test.request, agents: test.idle, testsPassed: nil)
    #expect(input.conflict == true && input.conflictFiles == ["a.txt"] && input.mainHasNewerCommits == 1)
    #expect(MergeRule.checks(input).contains { $0.offer == .askToMergeIn(branch: "trunk") })
    #expect(await !test.merge(named: []).succeeded)
    #expect(try await test.isMainClean)
    #expect(test.repo.exists(test.tree))
}

@MainActor
@Test func failingGitHookLeavesMainClean() async throws {
    let test = try await MergeCase()
    try test.repo.hook("pre-merge-commit", "echo no >&2; exit 1")
    let outcome = await test.merge(named: [])
    #expect(!outcome.succeeded && outcome.message.contains("no"))
    #expect(try await test.isMainClean)
    #expect(test.repo.exists(test.tree))
}

@MainActor
@Test func someoneElsesMergeIsNotAborted() async throws {
    let test = try await MergeCase()
    try await test.repo.git("merge", "--no-ff", "--no-commit", "worktree-one")
    #expect(await !test.merge().succeeded)
    #expect(test.repo.exists(test.repo.main + "/.git/MERGE_HEAD"))
}

@MainActor
@Test func changedMainOrAnotherBranchBlocks() async throws {
    let test = try await MergeCase()
    try await test.repo.git("checkout", "-q", "-b", "elsewhere")
    #expect(await !test.merge().succeeded)
    try await test.repo.git("checkout", "-q", "trunk")
    try test.repo.write("a.txt", "changed\n")
    #expect(await !test.merge().succeeded)
}

@Test func unmergedBranchSurvivesRemoval() async throws {
    let repo = try await PracticeRepository()
    let tree = try await repo.addWorktree("one")
    try repo.write("b.txt", "x\n", in: tree)
    try await repo.commit("work", in: tree)
    let remover = WorktreeRemover(runner: .shared)
    let check = await remover.check(tree, main: repo.main, inUse: false)
    #expect(check.allowed && check.keepsBranch)
    _ = await remover.remove(tree, main: repo.main, keepsBranch: check.keepsBranch)
    #expect(!repo.exists(tree))
    #expect(try await !repo.git("branch", "--list", "worktree-one").isEmpty)
}

@Test func noForbiddenArguments() async {
    for arguments in [["push"], ["branch", "-D", "x"], ["worktree", "remove", "--force", "x"], ["reset", "--hard"], ["stash"]] {
        #expect(await GitRunner.shared.run(arguments, in: "/tmp", reading: false).stderr == "refused")
    }
}

@Test func aNewBranchIsNotMergedWork() async throws {
    let repo = try await PracticeRepository()
    let worktree = try await repo.addWorktree("one")
    let runner = GitRunner.shared
    func merged() async throws -> Bool? {
        let head = try #require(await runner.head(in: worktree))
        return await runner.hasMergedWork(of: "worktree-one", commit: head, in: "trunk", directory: repo.main)
    }
    #expect(try await merged() == false)

    // Only catching up with the main folder is no work either.
    try repo.write("b.txt", "main\n")
    try await repo.commit("main goes on")
    try await repo.git("merge", "-q", "trunk", in: worktree)
    #expect(try await merged() == false)

    try repo.write("a.txt", "work\n", in: worktree)
    try await repo.commit("work", in: worktree)
    #expect(try await merged() == false)
    try await repo.git("merge", "-q", "worktree-one")
    #expect(try await merged() == true)
}
