import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

@MainActor
@Test func workOnASharedBranchGetsItsOwnBranchAndAPullRequest() async throws {
    let page = try await PracticePage(), repo = page.repo
    try await repo.addRemote()
    let pane = try await page.addAgent("login", in: repo.main)
    page.dashboard.select(pane.rawValue.uuidString)
    func step() -> BranchStep? { page.dashboard.model.detail?.worktree?.step }
    try repo.write("a.txt", "changed\n")
    try page.send("Stop", to: pane)
    try await page.until { step()?.action == .commitToNewBranch }

    try await repo.git("checkout", "-q", "-b", "feature/login")
    try await repo.commit("work")
    try page.send("Stop", to: pane)
    try await page.until { step()?.action == .pullRequest }
    #expect(step()?.stations.last?.title.contains("develop") == true)
    let base = try #require(page.workspace.gitMonitor?.worktree(at: repo.main)?.base)
    #expect(base.remoteName == "origin/develop")
    let load = await DiffLoader(runner: .shared).load(worktree: repo.main, scope: .allChanges, against: base)
    #expect(load.target == "develop" && load.files.map(\.path) == ["a.txt"])
}

@MainActor
@Test func aSharedBranchIsNeverMergedInto() async throws {
    let repo = try await PracticeRepository()
    try await repo.addRemote()
    let tree = try await repo.addWorktree("one")
    try repo.write("a.txt", "x\n", in: tree)
    let commit = try await repo.commit("work", in: tree)
    let before = try await repo.git("rev-parse", "HEAD")
    let request = MergeRequest(commit: commit, branch: "worktree-one", worktree: tree, main: repo.main, targetBranch: "develop")
    let outcome = await MergeController(runner: .shared).merge(request, agents: .init(inWorktree: false, inMain: false), cleanup: nil)
    #expect(!outcome.succeeded)
    #expect(try await repo.git("rev-parse", "HEAD") == before)
}

@Test func aNewCopyLeavesTheProjectAlone() async throws {
    let repo = try await PracticeRepository()
    try repo.write(".gitignore", "")
    try await repo.commit("ignore nothing")
    try repo.write("a.txt", "changed\n")
    let before = try await repo.git("status", "--porcelain")
    let maker = WorktreeMaker(runner: .shared)
    let path = repo.main + "/.claude/worktrees/login"
    #expect(await maker.make(name: "login", main: repo.main) == .made(path: path))
    #expect(try await repo.git("status", "--porcelain") == before)
    #expect(try await repo.git("branch", "--show-current", in: path) == "worktree-login")
    #expect(try await repo.git("rev-parse", "HEAD", in: path) == repo.git("rev-parse", "HEAD"))
    // The name is taken now, and a bad name never reaches Git.
    for name in ["login", "../x", ""] {
        guard case .failed = await maker.make(name: name, main: repo.main) else { Issue.record("made \(name)"); return }
    }
}

@MainActor
@Test func neighboursInOneFolderAreNamed() async throws {
    let page = try await PracticePage()
    let one = try await page.addAgent("one", in: page.repo.main), two = try await page.addAgent("two", in: page.repo.main)
    #expect(page.workspace.neighbours(of: one) == ["two"])
    let tree = try await page.repo.addWorktree("copy")
    try page.send("UserPromptSubmit", to: two, ["prompt": "x", "cwd": tree])
    try await page.until { page.workspace.neighbours(of: one).isEmpty }
    #expect(page.workspace.canMoveToCopy(one) && !page.workspace.canMoveToCopy(two))
}
