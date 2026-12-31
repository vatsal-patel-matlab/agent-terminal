import AgentCore
import Foundation
import Testing

private let project = "/tmp/shop"
private let mainCommit = "aaa1111"
private let aCommit = "bbb2222"

@Suite struct StartRuleTests {
@Test func afterMergedStartsFromMain() {
    let a = task("checkout-form", state: .merged)
    let b = task("cart", start: .afterMerged([a.id]))
    let mergedInApp = StartRule.decide(input(
        b, tasks: [a, b],
        facts: [a.id: PredecessorFacts(id: a.id, name: a.name, state: .merged, mergedInApp: true)]
    ))
    #expect(mergedInApp == .start(.mainFolder(commit: mainCommit)))

    let foundInTarget = StartRule.decide(input(
        b, tasks: [a, b],
        facts: [a.id: PredecessorFacts(
            id: a.id, name: a.name, state: .running, mergedInApp: false, commitsInTarget: true
        )]
    ))
    #expect(foundInTarget == .start(.mainFolder(commit: mainCommit)))
}

@Test func afterTestsStartsFromBranch() {
    let a = task("checkout-form", state: .running)
    let b = task("cart", start: .afterTests(a.id))
    let decision = StartRule.decide(input(
        b, tasks: [a, b],
        facts: [a.id: readyTests(a)],
        testCommand: "swift test"
    ))
    #expect(decision == .start(.branch(name: a.branchName, commit: aCommit)))
}

@Test func everyLineInSection9() {
    let a = task("checkout-form", state: .running)
    let b = task("cart", start: .afterTests(a.id))

    #expect(StartRule.passesTestsBlockedReason(testCommand: nil) != nil)
    #expect(StartRule.passesTestsBlockedReason(testCommand: "  ") != nil)
    #expect(StartRule.passesTestsBlockedReason(testCommand: "swift test") == nil)
    let noCommand = StartRule.decide(input(b, tasks: [a, b], facts: [a.id: readyTests(a)], testCommand: nil))
    #expect(isWait(noCommand))

    var done = readyTests(a)
    done.testedCommit = nil
    done.testsPassed = nil
    #expect(StartRule.decide(input(b, tasks: [a, b], facts: [a.id: done], testCommand: "swift test"))
        == .runTests(task: a.id, commit: aCommit))

    var dirty = readyTests(a)
    dirty.worktreeClean = false
    let dirtyDecision = StartRule.decide(input(b, tasks: [a, b], facts: [a.id: dirty], testCommand: "swift test"))
    #expect(waitReason(dirtyDecision)?.contains(a.name) == true)
    #expect(waitReason(dirtyDecision)?.contains("uncommitted") == true)

    var failed = readyTests(a)
    failed.testsPassed = false
    let failedDecision = StartRule.decide(input(b, tasks: [a, b], facts: [a.id: failed], testCommand: "swift test"))
    #expect(waitReason(failedDecision)?.contains(a.name) == true)

    var newCommit = readyTests(a)
    newCommit.commit = "ccc3333"
    newCommit.testedCommit = aCommit
    newCommit.testsPassed = true
    #expect(StartRule.decide(input(b, tasks: [a, b], facts: [a.id: newCommit], testCommand: "swift test"))
        == .runTests(task: a.id, commit: "ccc3333"))

    var alreadyRan = readyTests(a)
    alreadyRan.testsPassed = false
    alreadyRan.testedCommit = aCommit
    let once = StartRule.decide(input(b, tasks: [a, b], facts: [a.id: alreadyRan], testCommand: "swift test"))
    #expect(isWait(once))
    #expect(once != .runTests(task: a.id, commit: aCommit))

    var question = readyTests(a)
    question.lastMessage = "Should I keep the old form?"
    #expect(QueueText.endsWithQuestion(question.lastMessage))
    #expect(isWait(StartRule.decide(input(b, tasks: [a, b], facts: [a.id: question], testCommand: "swift test"))))

    var stopped = readyTests(a)
    stopped.state = .stopped
    #expect(isAsk(StartRule.decide(input(b, tasks: [a, b], facts: [a.id: stopped], testCommand: "swift test"))))
    let removed = StartRule.decide(input(
        b, tasks: [b],
        facts: [a.id: PredecessorFacts(id: a.id, name: a.name, present: false)],
        testCommand: "swift test"
    ))
    #expect(isAsk(removed))

    let onlyOne = StartCondition.afterTests(a.id)
    #expect(onlyOne.waitsFor.count == 1)

    var built = b
    built.state = .running
    #expect(StartRule.alsoContains(task: built, tasks: [a, built]) == [a.name])
    var mergedA = a
    mergedA.state = .merged
    #expect(StartRule.alsoContains(task: built, tasks: [mergedA, built]).isEmpty)

    let first = task("one", start: .now)
    let second = task("two", start: .now)
    let next = StartRule.nextStart(tasks: [first, second]) { item in
        StartRule.decide(input(item, tasks: [first, second]))
    }
    #expect(next?.0 == first.id)
    var starting = first
    starting.state = .starting
    let blocked = StartRule.nextStart(tasks: [starting, second]) { item in
        StartRule.decide(input(item, tasks: [starting, second], anotherStarting: item.id == second.id))
    }
    #expect(blocked == nil)
}

@Test func doneIsNotEnough() {
    let a = task("checkout-form", state: .running)
    let b = task("cart", start: .afterMerged([a.id]))
    let decision = StartRule.decide(input(
        b, tasks: [a, b],
        facts: [a.id: PredecessorFacts(
            id: a.id, name: a.name, state: .running, mergedInApp: false,
            commitsInTarget: false, agentStatus: .done, lastMessage: "All done."
        )]
    ))
    #expect(isWait(decision))
    #expect(decision != .start(.mainFolder(commit: mainCommit)))
}

@Test func testsForAnOldCommitDoNotCount() {
    let a = task("checkout-form", state: .running)
    let b = task("cart", start: .afterTests(a.id))
    var facts = readyTests(a)
    facts.commit = "new9999"
    facts.testedCommit = aCommit
    facts.testsPassed = true
    let decision = StartRule.decide(input(b, tasks: [a, b], facts: [a.id: facts], testCommand: "swift test"))
    #expect(decision == .runTests(task: a.id, commit: "new9999"))
    #expect(decision != .start(.branch(name: a.branchName, commit: "new9999")))
}

@Test func lookingAtTheTabDoesNotStopTheTests() {
    let a = task("checkout-form", state: .running)
    let b = task("cart", start: .afterTests(a.id))
    var facts = readyTests(a)
    facts.agentStatus = .ready
    #expect(isWait(StartRule.decide(input(b, tasks: [a, b], facts: [a.id: facts]))))
    facts.finishedLastTurn = true
    #expect(StartRule.decide(input(b, tasks: [a, b], facts: [a.id: facts]))
        == .start(.branch(name: a.branchName, commit: aCommit)))
}

@Test func circleNeverStarts() {
    let aID = UUID()
    let bID = UUID()
    let a = AgentTask(id: aID, text: "A", projectFolder: project, name: "task-a", start: .afterMerged([bID]))
    let b = AgentTask(id: bID, text: "B", projectFolder: project, name: "task-b", start: .afterMerged([aID]))
    let list = TaskList(tasks: [a, b])
    #expect(list.circleIDs() == [aID, bID])
    #expect(list.canWait(for: bID, from: aID) == false)
    let decision = StartRule.decide(input(
        a, tasks: [a, b],
        facts: [bID: PredecessorFacts(id: bID, name: b.name, state: .waiting)]
    ))
    #expect(waitReason(decision) == StartRule.circleReason)
}

@Test func afterSeveralTasks() {
    let a = task("checkout-form", state: .merged)
    let c = task("payments", state: .running)
    let b = task("cart", start: .afterMerged([a.id, c.id]))
    let oneReady = StartRule.decide(input(
        b, tasks: [a, c, b],
        facts: [
            a.id: PredecessorFacts(id: a.id, name: a.name, state: .merged, mergedInApp: true),
            c.id: PredecessorFacts(id: c.id, name: c.name, state: .running, commitsInTarget: false),
        ]
    ))
    #expect(isWait(oneReady))
    let both = StartRule.decide(input(
        b, tasks: [a, c, b],
        facts: [
            a.id: PredecessorFacts(id: a.id, name: a.name, state: .merged, mergedInApp: true),
            c.id: PredecessorFacts(id: c.id, name: c.name, state: .merged, mergedInApp: true),
        ]
    ))
    #expect(both == .start(.mainFolder(commit: mainCommit)))
}

@Test func gitErrorMeansWait() {
    let a = task("checkout-form", state: .running)
    let b = task("cart", start: .afterMerged([a.id]))
    #expect(isWait(StartRule.decide(input(b, tasks: [a, b], gitError: true))))
    let unknown = StartRule.decide(input(
        b, tasks: [a, b],
        facts: [a.id: PredecessorFacts(
            id: a.id, name: a.name, state: .running, commitsInTarget: nil, gitError: false
        )]
    ))
    #expect(waitReason(unknown) == StartRule.gitDidNotAnswer)
    var git = readyTests(a)
    git.gitError = true
    let tests = task("cart", start: .afterTests(a.id))
    #expect(waitReason(StartRule.decide(input(
        tests, tasks: [a, tests], facts: [a.id: git], testCommand: "swift test"
    ))) == StartRule.gitDidNotAnswer)
}
}

private func task(_ name: String, start: StartCondition = .now, state: TaskState = .waiting) -> AgentTask {
    AgentTask(text: name, projectFolder: project, name: name, start: start, state: state)
}

private func readyTests(_ a: AgentTask) -> PredecessorFacts {
    PredecessorFacts(
        id: a.id, name: a.name, state: .running, agentStatus: .done, lastMessage: "Finished the form.",
        worktreeClean: true, commit: aCommit, branch: a.branchName, testedCommit: aCommit, testsPassed: true
    )
}

private func input(
    _ task: AgentTask,
    tasks: [AgentTask],
    facts: [UUID: PredecessorFacts] = [:],
    testCommand: String? = "swift test",
    gitError: Bool = false,
    anotherStarting: Bool = false
) -> StartInput {
    StartInput(
        task: task, tasks: tasks, predecessors: facts, continued: true,
        testCommand: testCommand, gitError: gitError, mainFolderCommit: mainCommit,
        anotherStarting: anotherStarting
    )
}

private func isWait(_ decision: StartDecision) -> Bool {
    if case .wait = decision { return true }
    return false
}

private func isAsk(_ decision: StartDecision) -> Bool {
    if case .ask = decision { return true }
    return false
}

private func waitReason(_ decision: StartDecision) -> String? {
    if case .wait(let reason) = decision { return reason }
    return nil
}
