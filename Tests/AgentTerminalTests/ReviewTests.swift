import AgentCore
import AppKit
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

@MainActor
@Test func clearAsksFirst() async throws {
    let review = ReviewController(loader: loader)
    var isYes = false
    var questions = 0
    review.confirm = { _ in questions += 1; return isYes }
    review.show("/nowhere/one")
    await review.clearComments()
    #expect(questions == 0)
    review.addComment(try #require(draft), text: "why")
    await review.clearComments()
    #expect(questions == 1 && review.commentCount == 1)
    // Another worktree is chosen while the question is open.
    isYes = true
    review.confirm = { _ in review.show("/nowhere/two"); return isYes }
    await review.clearComments()
    #expect(review.commentCount == 0)
}

@MainActor
@Test func openTextStopsSendingAndStaysWithItsWorktree() async throws {
    let review = ReviewController(loader: loader)
    var sent = 0
    review.agentsIn = { _ in [PaneID()] }
    review.deliver = { _, _ in sent += 1; return true }
    review.noticeTime = {}
    review.show("/nowhere/one")
    review.addComment(try #require(draft), text: "why")
    review.panel.diff.onComment?(try #require(draft))
    try type("half", in: review.panel)
    await review.sendComments()
    #expect(sent == 0)
    review.show("/nowhere/two")
    #expect(!review.panel.isCommenting)
    review.show("/nowhere/one")
    #expect(review.panel.openComment?.text == "half")
    review.panel.cancelComment()
    await review.sendComments()
    #expect(sent == 1 && review.commentCount == 0)
}

@MainActor
@Test func aDestroyingQuestionHasNoReturnButton() {
    for destroys in [true, false] {
        let alert = CloseConfirmation.question("?", detail: "", button: "Delete", destroys: destroys)
        alert.layout()
        #expect(alert.buttons.contains { $0.keyEquivalent == "\r" } == !destroys)
        #expect(alert.buttons.last?.keyEquivalent == "\u{1b}")
    }
}

@MainActor
@Test func editorKeysWorkOnlyWithTheKeyboardInThePanel() throws {
    let review = ReviewController(loader: loader)
    review.show("/nowhere/one")
    let panel = review.panel
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
    let elsewhere = NSTextView()
    window.contentView?.addSubview(panel)
    window.contentView?.addSubview(elsewhere)
    panel.diff.onComment?(try #require(draft))
    let escape = try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false,
        keyCode: SubmitTextView.escapeKey
    ))
    window.makeFirstResponder(elsewhere)
    _ = panel.performKeyEquivalent(with: escape)
    #expect(panel.isCommenting)
    panel.diff.focus()
    _ = panel.performKeyEquivalent(with: escape)
    #expect(!panel.isCommenting)
}

private let draft = DiffCommentDraft(path: "a.txt", lines: [DiffLine(kind: .added, oldNumber: nil, newNumber: 2, text: "two")])

@MainActor
private func type(_ text: String, in view: NSView) throws {
    func find(_ view: NSView) -> SubmitTextView? {
        view as? SubmitTextView ?? view.subviews.lazy.compactMap(find).first
    }
    let field = try #require(find(view))
    field.insertText(text, replacementRange: field.selectedRange())
}

@Test func mixedSelectionIsAboutTheNewText() {
    let draft = DiffCommentDraft(path: "a", lines: [
        DiffLine(kind: .removed, oldNumber: 9, newNumber: nil, text: "old"),
        DiffLine(kind: .added, oldNumber: nil, newNumber: 12, text: "new"),
    ])
    #expect(draft?.side == .new && draft?.startLine == 12 && draft?.endLine == 12 && draft?.code == "new")
}
