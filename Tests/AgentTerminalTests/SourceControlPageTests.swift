import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

/// The Changes page on a real repository. Questions are answered by the test.
@MainActor
private final class ChangesPage {
    let repo: PracticeRepository
    let source: SourceControlController
    let review: ReviewController
    let defaults: UserDefaults
    var questions: [String] = []
    var answer = true
    var isWorking = false

    init(_ repo: PracticeRepository) async throws {
        self.repo = repo
        defaults = try #require(UserDefaults(suiteName: "test-" + UUID().uuidString))
        source = SourceControlController(maker: ChangeMaker(runner: .shared, trash: { url in
            try FileManager.default.removeItem(at: url)
            return nil
        }), defaults: defaults)
        review = ReviewController(loader: DiffLoader(runner: .shared), source: source)
        source.confirm = { [unowned self] in questions.append($0.text); return answer }
        source.isAgentWorking = { [unowned self] _ in isWorking }
        source.show(repo.main)
        await source.refresh()
    }

    /// Clicks start their own load, so the lines come a moment later.
    func shows(_ files: [String]) async throws {
        for _ in 0 ..< 400 where review.shown.files.map(\.path) != files { try await Task.sleep(for: .milliseconds(25)) }
        #expect(review.shown.files.map(\.path) == files)
    }

    func item(_ name: String) throws -> ChangeItem { try #require(source.model.items.first { $0.file.name == name }) }
}

@MainActor
@Test func commitClearsTheMessageAndAFailureKeepsIt() async throws {
    let repo = try await PracticeRepository()
    try repo.write("a.txt", "x\n")
    let page = try await ChangesPage(repo), model = page.source.model
    await page.source.commit()
    #expect(model.changes.unstaged.count == 1, "No message, no commit")
    try repo.hook("commit-msg", "echo bad words >&2; exit 1")
    model.message = "My words"
    await page.source.commit()
    #expect(model.problem == "bad words" && model.message == "My words")
    // The words are there again after a restart.
    let later = SourceControlController(maker: ChangeMaker(runner: .shared), defaults: page.defaults)
    later.show(repo.main)
    #expect(later.model.message == "My words")
    try repo.hook("commit-msg", "exit 0")
    await page.source.commit()
    #expect(model.problem == nil && model.message.isEmpty && model.changes.isEmpty)
    #expect(model.commits.map(\.subject) == ["My words", "start"])
}

@MainActor
@Test func discardAsksFirst() async throws {
    let repo = try await PracticeRepository()
    try repo.write("a.txt", "x\n")
    let page = try await ChangesPage(repo)
    page.answer = false
    await page.source.discard([try page.item("a.txt")])
    #expect(page.questions.count == 1 && page.source.model.changes.unstaged.count == 1)
    page.answer = true
    await page.source.discard([try page.item("a.txt")])
    #expect(page.source.model.changes.isEmpty)
}

@MainActor
@Test func pushToASharedBranchAsksAndAnOwnBranchDoesNot() async throws {
    let repo = try await PracticeRepository()
    try await repo.addRemote()
    let page = try await ChangesPage(repo)
    page.answer = false
    await page.source.sync()
    #expect(page.questions.count == 1 && page.source.model.sync == .publish(remote: "origin"))
    await page.source.switchTo("feature/x", isNew: true)
    #expect(page.source.model.status.branch == "feature/x")
    await page.source.sync()
    #expect(page.questions.count == 1 && page.source.model.sync == .upToDate(remote: "origin"))
}

@MainActor
@Test func branchStaysWhileAnAgentWorks() async throws {
    let repo = try await PracticeRepository()
    try await repo.git("branch", "other")
    let page = try await ChangesPage(repo)
    page.isWorking = true
    await page.source.switchTo("other")
    #expect(page.source.model.status.branch == "trunk" && page.source.model.problem != nil)
    page.isWorking = false
    await page.source.switchTo("other")
    #expect(page.source.model.status.branch == "other" && page.source.model.problem == nil)
}

@MainActor
@Test func theChosenFileIsFollowedWhenItIsStaged() async throws {
    let repo = try await PracticeRepository()
    try repo.write("a.txt", "one\nTWO\nthree\n")
    try repo.write("b.txt", "x\n")
    let page = try await ChangesPage(repo), model = page.source.model
    page.review.show(repo.main)
    page.review.panel.choose(.unstaged("a.txt"))
    try await page.shows(["a.txt"])
    await page.source.toggleStage([try page.item("a.txt")])
    await page.review.sourceChanged()
    #expect(model.selected == .staged("a.txt"))
    try await page.shows(["a.txt"])
    model.message = "one file"
    await page.source.commit()
    await page.review.sourceChanged()
    #expect(model.selected == .notCommitted)
    try await page.shows(["b.txt"])
}

@Test func longLinesWrapAndMatesAreFound() {
    func line(_ kind: DiffLine.Kind, _ text: String) -> DiffLine { DiffLine(kind: kind, oldNumber: 1, newNumber: 1, text: text) }
    let width: CGFloat = 340, room = DiffLineDrawing.columns(width)
    let one = DiffLineDrawing.rowHeight
    #expect(DiffLineDrawing.height(of: line(.added, ""), width: width) == one)
    #expect(DiffLineDrawing.height(of: line(.added, String(repeating: "x", count: room)), width: width) == one)
    #expect(DiffLineDrawing.height(of: line(.added, String(repeating: "x", count: room + 1)), width: width) == one * 2)
    #expect(DiffLineDrawing.height(of: line(.added, String(repeating: "漢", count: room)), width: width) > one)
    #expect(DiffLineDrawing.shownText(line(.added, "a\tb")) == "a   b")
    let lines = [line(.context, "c"), line(.removed, "a"), line(.removed, "b"), line(.added, "A"), line(.added, "B"), line(.added, "")]
    func list(_ lines: [DiffLine]) -> DiffRowList {
        DiffRowList(files: [DiffFile(
            path: "f", oldPath: nil, change: .modified, added: 0, removed: 0, isBinary: false, byteSize: nil,
            hunks: [DiffHunk(header: "@@ -1 +1 @@", lines: lines)], startsFolded: false
        )])
    }
    let even = list(Array(lines.dropLast()))
    #expect((0 ..< 5).map { even.mate(file: 0, hunk: 0, line: $0)?.text } == [nil, "A", "B", "a", "b"])
    #expect(list(lines).mate(file: 0, hunk: 0, line: 1) == nil, "Not one for one")
}
