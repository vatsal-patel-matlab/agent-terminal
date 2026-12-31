import AgentCore
import Foundation
import Testing

private let t0 = Date(timeIntervalSince1970: 1_000)
private let ready = PromptRule.Situation(
    paneOpen: true, status: .done, hasRunningCommand: true, bracketedPaste: true, hasUnsentText: false
)

private func event(_ kind: HookEvent.Kind, prompt: String? = nil, last: String? = nil, agent: String? = nil) -> HookEvent {
    HookEvent(sessionID: "s", agentID: agent, kind: kind, promptText: prompt, lastMessage: last)
}

private func filled(_ texts: [String]) -> PromptQueue {
    var queue = PromptQueue()
    texts.forEach { _ = queue.add($0, claudeReady: false) }
    return queue
}

private func sendFirst(_ queue: inout PromptQueue, at time: Date = t0) -> PromptQueue.Decision {
    queue.apply(event(.stop(hasBackgroundTasks: false), last: "Done."), now: time)
    return queue.advance(now: time.addingTimeInterval(1), situation: ready)
}

@Test func sendsInOrder() {
    var queue = filled(["one", "two"])
    #expect(sendFirst(&queue) == .send("one"))
    queue.apply(event(.userPromptSubmit, prompt: "one"), now: t0.addingTimeInterval(1.2))
    #expect(queue.items.map(\.text) == ["two"])
    #expect(sendFirst(&queue, at: t0.addingTimeInterval(2)) == .send("two"))
}

@Test func sendsOnlyAfterARealStop() {
    var queue = filled(["one"])
    queue.apply(event(.userPromptSubmit, prompt: "work"), now: t0)
    #expect(queue.advance(now: t0.addingTimeInterval(2), situation: ready) == .none)
    queue.apply(event(.stop(hasBackgroundTasks: true), last: "Done."), now: t0)
    #expect(queue.advance(now: t0.addingTimeInterval(2), situation: ready) == .none)
    queue.apply(event(.stop(hasBackgroundTasks: false), last: "Done."), now: t0)
    #expect(queue.advance(now: t0.addingTimeInterval(0.5), situation: ready) == .none)
    #expect(queue.advance(now: t0.addingTimeInterval(1), situation: ready) == .send("one"))
}

@Test func everyPauseReason() {
    var queue = filled(["one"])
    _ = sendFirst(&queue)
    _ = queue.advance(now: t0.addingTimeInterval(6), situation: ready)
    #expect(queue.pauseReason == PromptQueue.unconfirmed)

    queue = filled(["one"])
    queue.apply(event(.interrupt), now: t0)
    #expect(queue.pauseReason == PromptQueue.stoppedByYou)

    queue = filled(["one"])
    queue.apply(event(.stopFailure), now: t0)
    #expect(queue.pauseReason == PromptQueue.stoppedWithError)

    queue = filled(["one"])
    queue.apply(event(.sessionEnd), now: t0)
    #expect(queue.pauseReason == PromptQueue.claudeClosed)

    queue = filled(["one"])
    queue.sessionTakenOver()
    #expect(queue.pauseReason == PromptQueue.claudeClosed)

    queue = filled(["one"])
    queue.apply(event(.stop(hasBackgroundTasks: false), last: "Done."), now: t0)
    var typed = ready
    typed.hasUnsentText = true
    #expect(queue.advance(now: t0.addingTimeInterval(1), situation: typed) == .none)
    #expect(queue.pauseReason == PromptQueue.unsentText)

    queue = filled(["one"])
    queue.apply(event(.stop(hasBackgroundTasks: false), last: "Done."), now: t0)
    var idle = ready
    idle.hasRunningCommand = false
    #expect(queue.advance(now: t0.addingTimeInterval(1), situation: idle) == .none)
    #expect(queue.pauseReason == PromptQueue.notReady)

    queue = filled(["one"])
    queue.apply(event(.stop(hasBackgroundTasks: false), last: "Shall I continue?"), now: t0)
    #expect(queue.advance(now: t0.addingTimeInterval(1), situation: ready) == .none)
    #expect(queue.pauseReason == PromptQueue.askedSomething)

    queue = filled(["one"])
    queue.pauseByUser()
    #expect(queue.pauseReason == PromptQueue.pausedByYou)
}

@Test func neverSendsTwice() {
    var queue = filled(["one"])
    #expect(sendFirst(&queue) == .send("one"))
    #expect(queue.advance(now: t0.addingTimeInterval(1.5), situation: ready) == .none)
    queue.apply(event(.stop(hasBackgroundTasks: false), last: "Done."), now: t0.addingTimeInterval(1.5))
    #expect(queue.advance(now: t0.addingTimeInterval(3), situation: ready) == .none)
}

@Test func noConfirmationPausesAfterFiveSeconds() {
    var queue = filled(["one"])
    _ = sendFirst(&queue)
    #expect(queue.advance(now: t0.addingTimeInterval(5.9), situation: ready) == .none)
    _ = queue.advance(now: t0.addingTimeInterval(6), situation: ready)
    #expect(queue.pauseReason == PromptQueue.unconfirmed)
    #expect(queue.items.first?.maybeSent == true)
    #expect(!queue.canResume)
}

@Test func lateConfirmationRemovesThePrompt() {
    var queue = filled(["one", "two"])
    _ = sendFirst(&queue)
    _ = queue.advance(now: t0.addingTimeInterval(6), situation: ready)
    queue.apply(event(.userPromptSubmit, prompt: "one"), now: t0.addingTimeInterval(7))
    #expect(queue.items.map(\.text) == ["two"])
    #expect(queue.state == .waiting)
}

@Test func anotherPromptDoesNotConfirm() {
    var queue = filled(["one"])
    _ = sendFirst(&queue)
    queue.apply(event(.userPromptSubmit, prompt: "something else"), now: t0.addingTimeInterval(1.2))
    #expect(queue.items.map(\.text) == ["one"])
    #expect(queue.state == .sending)
}

@Test func ownPromptDoesNotPause() {
    var queue = filled(["one"])
    queue.apply(event(.userPromptSubmit, prompt: "my own task"), now: t0)
    #expect(queue.state == .waiting)
    #expect(queue.pauseReason == nil)
}

@Test func permissionDoesNotPause() {
    var queue = filled(["one"])
    queue.apply(event(.permissionRequest(toolName: "Bash", permissionMode: "default")), now: t0)
    queue.apply(event(.preToolUse(toolName: "AskUserQuestion")), now: t0)
    #expect(queue.state == .waiting)
}

@Test func theSentPromptCannotBeChanged() {
    var queue = filled(["one", "two"])
    _ = sendFirst(&queue)
    let first = queue.items[0].id
    #expect(queue.edit(first, text: "changed") == nil)
    queue.remove(first)
    queue.move(first, by: 1)
    #expect(queue.items.map(\.text) == ["one", "two"])
}

@Test func shellAndSlashPromptsAreRefused() {
    var queue = PromptQueue()
    #expect(queue.add("!ls", claudeReady: false) == .shell)
    #expect(queue.add("/help", claudeReady: false) == .slash)
    #expect(queue.add("  ", claudeReady: false) == .empty)
    #expect(queue.add(String(repeating: "a", count: 20_001), claudeReady: false) == .tooLong)
    #expect(queue.items.isEmpty)
}

@Test func questionAtTheEndPauses() {
    var queue = filled(["one"])
    queue.apply(event(.stop(hasBackgroundTasks: false), last: "Done. Next?"), now: t0)
    #expect(queue.advance(now: t0.addingTimeInterval(1), situation: ready) == .none)
    #expect(queue.pauseReason == PromptQueue.askedSomething)
}

@Test func pastedWrappersStillMatch() {
    #expect(QueueText.matches("one\ntwo", eventPrompt: "<pasted_content id=\"1\">\none\ntwo\n</pasted_content id=\"1\">"))
}

@Test func resumeSendsWhenClaudeIsReady() {
    var queue = filled(["one"])
    queue.pauseByUser()
    queue.resume(now: t0, readyToSend: true)
    #expect(queue.advance(now: t0.addingTimeInterval(0.5), situation: ready) == .none)
    #expect(queue.advance(now: t0.addingTimeInterval(1), situation: ready) == .send("one"))
}

@Test func resumeWaitsForStopWhenClaudeIsWorking() {
    var queue = filled(["one"])
    queue.pauseByUser()
    queue.resume(now: t0, readyToSend: false)
    #expect(queue.advance(now: t0.addingTimeInterval(2), situation: ready) == .none)
    #expect(queue.state == .waiting)
}

@Test func confirmationAfterInterruptStaysPaused() {
    var queue = filled(["one", "two"])
    _ = sendFirst(&queue)
    queue.apply(event(.interrupt), now: t0.addingTimeInterval(1.2))
    queue.apply(event(.userPromptSubmit, prompt: "one"), now: t0.addingTimeInterval(1.3))
    #expect(queue.items.map(\.text) == ["two"])
    #expect(queue.pauseReason == PromptQueue.stoppedByYou)
}

@Test func failedPastePausesWithoutSendingAgain() {
    var queue = filled(["one"])
    _ = sendFirst(&queue)
    queue.sendFailed()
    #expect(queue.pauseReason == PromptQueue.notReady)
    #expect(queue.items.first?.maybeSent != true)
    #expect(queue.advance(now: t0.addingTimeInterval(6), situation: ready) == .none)
}

private func situation(_ status: AgentStatus) -> PromptRule.Situation {
    var situation = ready
    situation.status = status
    return situation
}

@Test func messageGoesOutNowWhenClaudeIsReady() {
    var queue = PromptQueue()
    #expect(queue.say("Which port?", situation: ready, now: t0).decision == .send("Which port?"))
    #expect(queue.say("  ", situation: ready, now: t0).problem == .empty)
}

@Test func messageWaitsWhileClaudeWorks() {
    var queue = PromptQueue()
    for status: AgentStatus in [.working, .waitingPermission, .askingQuestion] {
        #expect(queue.say("later", situation: situation(status), now: t0).decision == .none)
    }
    #expect(sendFirst(&queue) == .send("later"))
}

@Test func answerGoesBeforeAQueueThatClaudeStoppedWithAQuestion() {
    var queue = filled(["next task"])
    queue.apply(event(.stop(hasBackgroundTasks: false), last: "Which port?"), now: t0)
    _ = queue.advance(now: t0 + 1, situation: ready)
    #expect(queue.pauseReason == PromptQueue.askedSomething)
    #expect(queue.say("3000", situation: ready, now: t0 + 2).decision == .send("3000"))
    queue.apply(event(.userPromptSubmit, prompt: "3000"), now: t0 + 3)
    #expect(sendFirst(&queue, at: t0 + 4) == .send("next task"))
}

@Test func messageDoesNotEndYourPause() {
    var queue = filled(["next task"])
    queue.pauseByUser()
    #expect(queue.say("hello", situation: ready, now: t0).decision == .send("hello"))
    queue.apply(event(.userPromptSubmit, prompt: "hello"), now: t0 + 1)
    #expect(queue.pauseReason == PromptQueue.pausedByYou)
    #expect(queue.items.map(\.text) == ["next task"])
}

@Test func messageNeverPassesAPromptThatMayHaveArrived() {
    var queue = filled(["one"])
    _ = sendFirst(&queue)
    _ = queue.advance(now: t0 + 9, situation: ready)
    #expect(queue.say("two", situation: ready, now: t0 + 10).decision == .none)
    #expect(queue.items.map(\.text) == ["one", "two"])
    #expect(queue.items[0].maybeSent)
}
