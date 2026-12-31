import AgentCore
import Foundation
import Testing

private let parts = HandoffParts(
    taskText: "Add a login page",
    summary: "The form is in place.",
    changedFiles: ["src/Login.tsx"],
    branch: "worktree-login-page",
    commit: "abc1234"
)

@Suite struct HandoffTextTests {
@Test func everyPartCanBeOff() {
    var onlyTask = parts
    onlyTask.includeSummary = false
    onlyTask.includeChangedFiles = false
    onlyTask.includeBranch = false
    let taskText = ready(HandoffText.build(onlyTask))
    #expect(taskText.contains("Add a login page"))
    #expect(!taskText.contains("The form is in place."))
    #expect(!taskText.contains("src/Login.tsx"))
    #expect(!taskText.contains("abc1234"))

    var onlySummary = parts
    onlySummary.includeTask = false
    onlySummary.includeChangedFiles = false
    onlySummary.includeBranch = false
    #expect(ready(HandoffText.build(onlySummary)).contains("The form is in place."))

    var onlyFiles = parts
    onlyFiles.includeTask = false
    onlyFiles.includeSummary = false
    onlyFiles.includeBranch = false
    #expect(ready(HandoffText.build(onlyFiles)).contains("src/Login.tsx"))

    var onlyBranch = parts
    onlyBranch.includeTask = false
    onlyBranch.includeSummary = false
    onlyBranch.includeChangedFiles = false
    #expect(ready(HandoffText.build(onlyBranch)).contains("worktree-login-page"))
}

@Test func manyFilesAreCut() {
    var many = parts
    many.changedFiles = (1...62).map { "file-\($0).txt" }
    let text = ready(HandoffText.build(many))
    #expect(text.contains("file-1.txt"))
    #expect(text.contains("file-50.txt"))
    #expect(!text.contains("file-51.txt"))
    #expect(text.contains("and 12 more"))
}

@Test func handoffHiddenCharactersAreShown() {
    var hidden = parts
    hidden.taskText = "a\u{200B}b"
    hidden.summary = "c\u{200B}d"
    hidden.changedFiles = ["e\u{200B}f"]
    hidden.branch = "g\u{200B}h"
    let text = ready(HandoffText.build(hidden))
    #expect(text.contains("U+200B"))
    #expect(!text.contains("\u{200B}"))
}

@Test func handoffTooLongIsRefused() {
    var long = parts
    long.includeSummary = true
    long.summary = String(repeating: "a", count: QueueText.promptLimit + 1)
    #expect(HandoffText.build(long) == .refused(HandoffText.tooLong))
}

@Test func summaryComesFromTheNextStop() {
    var memory = HandoffMemory(parts: parts)
    memory.parts.summary = "old"
    memory.applyStop(lastMessage: "ignored")
    #expect(memory.parts.summary == "old")
    memory.askForSummary()
    #expect(HandoffText.summaryPrompt.contains("handoff"))
    memory.applyStop(lastMessage: "What is done: the form.")
    #expect(memory.parts.summary == "What is done: the form.")
    memory.applyStop(lastMessage: "later")
    #expect(memory.parts.summary == "What is done: the form.")
}

@Test func otherProjectIsNotOffered() {
    let here = PaneID()
    let there = PaneID()
    let offered = HandoffText.offered(
        [
            HandoffCandidate(pane: here, projectFolder: "/tmp/shop"),
            HandoffCandidate(pane: there, projectFolder: "/tmp/other"),
        ],
        sourceProject: "/tmp/shop"
    )
    #expect(offered.map(\.pane) == [here])
}

@Test func notSentKeepsTheText() {
    var memory = HandoffMemory(parts: parts, editedText: "Please continue from the form.")
    let before = memory.shownText
    memory.noteSend(succeeded: false)
    #expect(memory.shownText == before)
    #expect(memory.editedText == "Please continue from the form.")
}
}

private func ready(_ build: HandoffBuild) -> String {
    if case .ready(let text) = build { return text }
    return ""
}
