import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

private let loader = DiffLoader(runner: .shared)

@Test func newFilesAndUserGitSettings() async throws {
    let repo = try await PracticeRepository()
    try await repo.git("config", "diff.mnemonicPrefix", "true")
    try await repo.git("config", "color.ui", "always")
    let tree = try await repo.addWorktree("one")
    try repo.write("a.txt", "one\nTWO\nthree\n", in: tree)
    try repo.write("neu ü.txt", "hello\n", in: tree)
    let load = await loader.load(worktree: tree, scope: .notCommitted)
    #expect(load.files.map(\.path) == ["a.txt", "neu ü.txt"])
    #expect(load.files.last?.change == .added && load.files.last?.added == 1)
    #expect(load.branch == "worktree-one" && load.target == "trunk")
}

@Test func closestBaseWins() async throws {
    let repo = try await PracticeRepository()
    let old = try await repo.git("rev-parse", "HEAD")
    try repo.write("others.txt", "x\n")
    let remote = try await repo.commit("other people")
    let tree = try await repo.addWorktree("one")
    try repo.write("mine.txt", "x\n", in: tree)
    try await repo.commit("mine", in: tree)
    // Local trunk is behind its remote version.
    try await repo.git("update-ref", "refs/remotes/origin/trunk", remote)
    try await repo.git("config", "remote.origin.url", "/nowhere")
    try await repo.git("config", "remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
    try await repo.git("config", "branch.trunk.remote", "origin")
    try await repo.git("config", "branch.trunk.merge", "refs/heads/trunk")
    try await repo.git("reset", "-q", "--hard", old)
    let load = await loader.load(worktree: tree, scope: .allChanges)
    #expect(load.files.map(\.path) == ["mine.txt"])
}

@Test func tooLargeStillListsFiles() async throws {
    let repo = try await PracticeRepository()
    try repo.write("a.txt", "x\n")
    try repo.write("big.txt", String(repeating: "0123456789\n", count: 1_100_000))
    let load = await loader.load(worktree: repo.main, scope: .notCommitted)
    #expect(load.tooLarge)
    #expect(load.files.map(\.path) == ["a.txt", "big.txt"])
}

@Test func gitErrorIsNotNoChanges() async {
    #expect(await loader.load(worktree: "/nowhere", scope: .allChanges).failed)
}

@Test func newContentOfTheSameFileIsSeen() async throws {
    let repo = try await PracticeRepository()
    try repo.write("a.txt", "x\n")
    let before = await loader.stamp(worktree: repo.main)
    #expect(await loader.stamp(worktree: repo.main) == before)
    try repo.write("a.txt", "longer\n")
    #expect(await loader.stamp(worktree: repo.main) != before)
}

@MainActor
@Test func commentsBelongToOneWorktreeAndStayUntilSent() async throws {
    let repo = try await PracticeRepository()
    let one = try await repo.addWorktree("one")
    let two = try await repo.addWorktree("two")
    let pane = PaneID()
    var sent: [String] = []
    var takes = false
    let review = ReviewController(loader: loader)
    review.agentsIn = { _ in [pane] }
    review.deliver = { text, _ in sent.append(text); return takes }
    review.show(one)
    let line = DiffLine(kind: .added, oldNumber: nil, newNumber: 2, text: "two")
    review.addComment(try #require(DiffCommentDraft(path: "a.txt", lines: [line])), text: "why")
    review.show(two)
    await review.sendComments()
    #expect(sent.isEmpty)
    review.show(one)
    // The line moved, but it is still there.
    try repo.write("a.txt", "zero\none\ntwo\n", in: one)
    await review.sendComments()
    #expect(sent.count == 1 && review.commentCount == 1)
    #expect(sent[0].contains("This code has changed") == false)
    takes = true
    try repo.write("a.txt", "gone\n", in: one)
    await review.sendComments()
    #expect(review.commentCount == 0 && sent.last?.contains("This code has changed") == true)
}

@Test func mixedSelectionIsAboutTheNewText() {
    let draft = DiffCommentDraft(path: "a", lines: [
        DiffLine(kind: .removed, oldNumber: 9, newNumber: nil, text: "old"),
        DiffLine(kind: .added, oldNumber: nil, newNumber: 12, text: "new"),
    ])
    #expect(draft?.side == .new && draft?.startLine == 12 && draft?.endLine == 12 && draft?.code == "new")
}
