import AgentCore
import Foundation
import Testing

private let pane = PaneID()
private let t0 = Date(timeIntervalSince1970: 1_000_000)

private func log(_ events: [HookEvent]) -> ActivityLog {
    var log = ActivityLog()
    for (index, event) in events.enumerated() {
        log.apply(pane: pane, event: event, at: t0 + Double(index), worktree: nil)
    }
    return log
}

private func event(_ kind: HookEvent.Kind, prompt: String? = nil, last: String? = nil, command: String? = nil) -> HookEvent {
    HookEvent(
        sessionID: "s", agentID: nil, kind: kind, promptText: prompt, lastMessage: last,
        tool: ToolFields(name: command == nil ? nil : "Bash", useID: command, command: command)
    )
}

@Test func everyPromptIsOneTurn() throws {
    let turns = log([
        event(.userPromptSubmit, prompt: "Build the backend"),
        event(.postToolUse, command: "npm test"),
        event(.stop(hasBackgroundTasks: false), last: "It runs on port 3000."),
        event(.userPromptSubmit, prompt: "Add a login"),
        event(.preToolUse(toolName: "Bash"), command: "npm run build"),
    ]).turns(of: pane)
    #expect(turns.map(\.prompt) == ["Build the backend", "Add a login"])
    #expect(turns.map(\.reply) == ["It runs on port 3000.", nil])
    #expect(turns.map(\.state) == [.finished, .working])
    #expect(turns.map(\.steps.count) == [1, 1])
    #expect(turns[0].endedAt == t0 + 2)
    #expect(turns[1].steps[0].open)
}

@Test func turnWithoutAPrompt() {
    #expect(log([]).turns(of: pane).isEmpty)
    let turns = log([event(.postToolUse, command: "ls"), event(.stop(hasBackgroundTasks: false))]).turns(of: pane)
    #expect(turns.count == 1)
    #expect(turns[0].prompt == nil && turns[0].reply == nil)
}

@Test func turnsThatDoNotFinish() {
    let start = event(.userPromptSubmit, prompt: "Go")
    #expect(log([start, event(.interrupt)]).turns(of: pane).last?.state == .interrupted)
    #expect(log([start, event(.stopFailure)]).turns(of: pane).last?.state == .failed)
}

@Test func backgroundWorkGoesOnInTheSameTurn() {
    let start = [event(.userPromptSubmit, prompt: "Go"), event(.stop(hasBackgroundTasks: true), last: "Started")]
    let going = log(start + [event(.postToolUse, command: "ls")]).turns(of: pane)
    #expect(going.count == 1 && going[0].state == .working && going[0].endedAt == nil)
    let done = log(start + [event(.postToolUse, command: "ls"), event(.stop(hasBackgroundTasks: false), last: "Ready")])
    #expect(done.turns(of: pane).map(\.reply) == ["Ready"])
}

@Test func messagesAreCleanAndLimited() {
    let long = String(repeating: "a", count: QueueText.promptLimit + 5)
    let turns = log([
        event(.userPromptSubmit, prompt: "<pasted_content id=\"1\">\nhid\u{200B}den\n</pasted_content>"),
        event(.stop(hasBackgroundTasks: false), last: long),
    ]).turns(of: pane)
    #expect(turns[0].prompt == "hid⟨U+200B⟩den")
    #expect(turns[0].reply?.count == QueueText.promptLimit + 1)
}
