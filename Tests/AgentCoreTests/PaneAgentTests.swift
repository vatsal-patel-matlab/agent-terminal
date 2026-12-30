import AgentCore
import Testing

struct EventRow: Sendable, CustomTestStringConvertible {
    let label: String
    let start: AgentStatus
    let kind: HookEvent.Kind
    let expected: AgentStatus
    var agent: String? = nil
    var waiter: PaneAgent.Waiter? = nil
    var session: String = "s1"
    var owner: String? = "s1"

    var testDescription: String { label }
}

let allStatuses: [AgentStatus] = [
    .noAgent, .ready, .working, .waitingPermission, .askingQuestion, .done, .failed,
]

@Test(arguments: eventRows)
func everyEventRow(row: EventRow) {
    var pane = PaneAgent(status: row.start, ownerSession: row.owner, waiter: row.waiter)
    _ = pane.apply(event: HookEvent(sessionID: row.session, agentID: row.agent, kind: row.kind))
    #expect(pane.status == row.expected)
}

@Test(arguments: keyRows)
func everyKeyAndViewRow(row: KeyRow) {
    var pane = PaneAgent(status: row.start, ownerSession: "s1", waiter: row.waiter)
    let outcome: PaneApplyOutcome
    switch row.action {
    case .key(let key):
        outcome = pane.apply(key: key)
    case .viewed:
        outcome = pane.viewed()
    case .processGone:
        outcome = pane.agentProcessGone()
    }
    #expect(pane.status == row.expected)
    if row.start == row.expected {
        #expect(outcome == .unchanged)
    }
}

@Test func questionArrivingTwiceStaysAQuestion() {
    var pane = PaneAgent(status: .working, ownerSession: "s1")
    _ = pane.apply(event: event(.preToolUse(toolName: "AskUserQuestion")))
    #expect(pane.status == .askingQuestion)
    _ = pane.apply(event: event(.permissionRequest(toolName: "AskUserQuestion", permissionMode: "default")))
    #expect(pane.status == .askingQuestion)
    _ = pane.apply(event: event(.notification(type: "permission_prompt")))
    #expect(pane.status == .askingQuestion)
}

@Test func subagentPermissionIsNotClearedByAnotherAgent() {
    var pane = PaneAgent(
        status: .waitingPermission,
        ownerSession: "s1",
        waiter: .subagent("a1")
    )
    _ = pane.apply(event: event(.postToolUse, agent: "a2"))
    #expect(pane.status == .waitingPermission)
    _ = pane.apply(event: event(.postToolUse))
    #expect(pane.status == .waitingPermission)
    _ = pane.apply(event: event(.postToolUse, agent: "a1"))
    #expect(pane.status == .working)
}

@Test func subagentNeverMarksDoneOrFailed() {
    for start in allStatuses {
        var pane = PaneAgent(status: start, ownerSession: "s1")
        _ = pane.apply(event: event(.stop(hasBackgroundTasks: false), agent: "a1"))
        #expect(pane.status == start)
        _ = pane.apply(event: event(.stopFailure, agent: "a1"))
        #expect(pane.status == start)
    }
}

@Test func subagentWorkAfterDoneStaysDone() {
    var pane = PaneAgent(status: .done, ownerSession: "s1")
    _ = pane.apply(event: event(.postToolUse, agent: "a1"))
    #expect(pane.status == .done)
}

@Test func stopWithBackgroundTasksKeepsASubagentWaiting() {
    var pane = PaneAgent(
        status: .waitingPermission,
        ownerSession: "s1",
        waiter: .subagent("a1")
    )
    _ = pane.apply(event: event(.stop(hasBackgroundTasks: true)))
    #expect(pane.status == .waitingPermission)
}

@Test func compactionDuringWorkStaysWorking() {
    var pane = PaneAgent(status: .working, ownerSession: "s1")
    _ = pane.apply(event: event(.sessionStart(source: "compact")))
    #expect(pane.status == .working)
}

@Test func lateSessionStartDoesNotHideWorking() {
    var pane = PaneAgent(status: .working, ownerSession: "s1")
    _ = pane.apply(event: event(.sessionStart(source: "startup")))
    #expect(pane.status == .working)
}

@Test func nestedClaudeIsIgnoredWhileWorking() {
    var pane = PaneAgent(status: .working, ownerSession: "s1")
    for kind: HookEvent.Kind in [
        .sessionStart(source: "startup"),
        .userPromptSubmit,
        .stop(hasBackgroundTasks: false),
        .sessionEnd,
    ] {
        let outcome = pane.apply(event: HookEvent(sessionID: "nested", agentID: nil, kind: kind))
        #expect(outcome == .ignored(reason: "other session"))
        #expect(pane.status == .working)
    }
}

@Test func clearSwitchesSessionEndThenStart() {
    var pane = PaneAgent(status: .working, ownerSession: "A")
    _ = pane.apply(event: HookEvent(sessionID: "A", agentID: nil, kind: .sessionEnd))
    #expect(pane.status == .noAgent)
    _ = pane.apply(event: HookEvent(sessionID: "B", agentID: nil, kind: .sessionStart(source: "startup")))
    #expect(pane.status == .ready)
}

@Test func clearSwitchesSessionStartThenEnd() {
    var pane = PaneAgent(status: .ready, ownerSession: "A")
    _ = pane.apply(event: HookEvent(sessionID: "B", agentID: nil, kind: .sessionStart(source: "startup")))
    #expect(pane.status == .ready)
    let outcome = pane.apply(event: HookEvent(sessionID: "A", agentID: nil, kind: .sessionEnd))
    #expect(outcome == .ignored(reason: "other session"))
    #expect(pane.status == .ready)
}

@Test func secondClaudeAfterDoneTakesOver() {
    var pane = PaneAgent(status: .done, ownerSession: "A")
    _ = pane.apply(event: HookEvent(sessionID: "B", agentID: nil, kind: .userPromptSubmit))
    #expect(pane.status == .working)
}

@Test func lateStopAfterSessionEndIsIgnored() {
    var pane = PaneAgent(status: .working, ownerSession: "A")
    _ = pane.apply(event: HookEvent(sessionID: "A", agentID: nil, kind: .sessionEnd))
    let outcome = pane.apply(event: HookEvent(sessionID: "A", agentID: nil, kind: .stop(hasBackgroundTasks: false)))
    #expect(outcome == .ignored(reason: "ended last session"))
    #expect(pane.status == .noAgent)
}

@Test func resumingTheEndedSessionWorks() {
    var pane = PaneAgent(status: .working, ownerSession: "A")
    _ = pane.apply(event: HookEvent(sessionID: "A", agentID: nil, kind: .sessionEnd))
    _ = pane.apply(event: HookEvent(sessionID: "A", agentID: nil, kind: .sessionStart(source: "resume")))
    #expect(pane.status == .ready)
}

@Test func sessionEndWithNoOwnerIsIgnored() {
    var pane = PaneAgent()
    let outcome = pane.apply(event: event(.sessionEnd))
    #expect(outcome == .ignored(reason: "sessionEnd with no owner"))
    #expect(pane.status == .noAgent)
}

@Test func compactFromAnotherSessionTakesOverButStaysWorking() {
    var pane = PaneAgent(status: .working, ownerSession: "A")
    _ = pane.apply(event: HookEvent(sessionID: "B", agentID: nil, kind: .sessionStart(source: "compact")))
    #expect(pane.status == .working)
    _ = pane.apply(event: HookEvent(sessionID: "B", agentID: nil, kind: .userPromptSubmit))
    #expect(pane.status == .working)
}

@Test func unknownEventDoesNotChangeStatus() {
    var pane = PaneAgent(status: .working, ownerSession: "s1")
    let outcome = pane.apply(event: event(.unknown(name: "Banana")))
    #expect(outcome == .ignored(reason: "unknown event"))
    #expect(pane.status == .working)
}

@Test func leavingAWaitClearsWaiterSoLaterPostToolUseUsesMainRules() {
    var pane = PaneAgent(
        status: .waitingPermission,
        ownerSession: "s1",
        waiter: .subagent("a1")
    )
    _ = pane.apply(event: event(.postToolUse, agent: "a1"))
    #expect(pane.status == .working)
    _ = pane.apply(event: event(.stop(hasBackgroundTasks: false)))
    #expect(pane.status == .done)
}

struct KeyRow: Sendable, CustomTestStringConvertible {
    enum Action: Sendable {
        case key(PaneKey)
        case viewed
        case processGone
    }

    let label: String
    let start: AgentStatus
    let action: Action
    let expected: AgentStatus
    var waiter: PaneAgent.Waiter? = nil

    var testDescription: String { label }
}

let eventRows: [EventRow] = sessionStartRows + promptAndToolRows + notificationRows
    + postToolRows + stopRows + subagentIgnoredRows

let sessionStartRows: [EventRow] = {
    var rows: [EventRow] = [
        EventRow(label: "compact no agent -> ready", start: .noAgent, kind: .sessionStart(source: "compact"), expected: .ready, owner: nil),
    ]
    for status in allStatuses where status != .noAgent {
        rows.append(EventRow(
            label: "compact \(status.logName) stays",
            start: status,
            kind: .sessionStart(source: "compact"),
            expected: status
        ))
    }
    for status in allStatuses where status.isMidTurn {
        rows.append(EventRow(
            label: "late startup \(status.logName) stays",
            start: status,
            kind: .sessionStart(source: "startup"),
            expected: status
        ))
    }
    for status in allStatuses {
        rows.append(EventRow(
            label: "startup \(status.logName) from other idle session",
            start: status,
            kind: .sessionStart(source: "startup"),
            expected: status.isMidTurn ? status : .ready,
            session: status.isMidTurn ? "s1" : "s2"
        ))
        rows.append(EventRow(
            label: "missing source \(status.logName) -> ready",
            start: status,
            kind: .sessionStart(source: nil),
            expected: .ready
        ))
        rows.append(EventRow(
            label: "unknown source \(status.logName) -> ready",
            start: status,
            kind: .sessionStart(source: "mystery"),
            expected: .ready
        ))
        rows.append(EventRow(
            label: "resume \(status.logName) -> ready",
            start: status,
            kind: .sessionStart(source: "resume"),
            expected: .ready
        ))
        rows.append(EventRow(
            label: "clear \(status.logName) -> ready",
            start: status,
            kind: .sessionStart(source: "clear"),
            expected: .ready
        ))
    }
    return rows
}()

let promptAndToolRows: [EventRow] = {
    var rows: [EventRow] = []
    for status in allStatuses {
        rows.append(EventRow(
            label: "prompt \(status.logName) -> working",
            start: status,
            kind: .userPromptSubmit,
            expected: .working
        ))
        rows.append(EventRow(
            label: "ask tool \(status.logName) -> asking",
            start: status,
            kind: .preToolUse(toolName: "AskUserQuestion"),
            expected: .askingQuestion
        ))
        rows.append(EventRow(
            label: "other tool \(status.logName) stays",
            start: status,
            kind: .preToolUse(toolName: "Bash"),
            expected: status
        ))
        rows.append(EventRow(
            label: "dontAsk \(status.logName) stays",
            start: status,
            kind: .permissionRequest(toolName: "Bash", permissionMode: "dontAsk"),
            expected: status
        ))
        rows.append(EventRow(
            label: "permission ask \(status.logName) -> asking",
            start: status,
            kind: .permissionRequest(toolName: "AskUserQuestion", permissionMode: "default"),
            expected: .askingQuestion
        ))
        rows.append(EventRow(
            label: "permission bash \(status.logName) -> waiting",
            start: status,
            kind: .permissionRequest(toolName: "Bash", permissionMode: "default"),
            expected: .waitingPermission
        ))
        rows.append(EventRow(
            label: "permission ExitPlanMode \(status.logName) -> waiting",
            start: status,
            kind: .permissionRequest(toolName: "ExitPlanMode", permissionMode: "default"),
            expected: .waitingPermission
        ))
        rows.append(EventRow(
            label: "permission missing name \(status.logName) -> waiting",
            start: status,
            kind: .permissionRequest(toolName: nil, permissionMode: "default"),
            expected: .waitingPermission
        ))
    }
    return rows
}()

let notificationRows: [EventRow] = {
    var rows: [EventRow] = []
    for status in allStatuses {
        rows.append(EventRow(
            label: "permission_prompt \(status.logName)",
            start: status,
            kind: .notification(type: "permission_prompt"),
            expected: status.isWaitingOrAsking ? status : .waitingPermission
        ))
        rows.append(EventRow(
            label: "elicitation_dialog \(status.logName)",
            start: status,
            kind: .notification(type: "elicitation_dialog"),
            expected: status.isWaitingOrAsking ? status : .askingQuestion
        ))
        rows.append(EventRow(
            label: "elicitation_url_dialog \(status.logName)",
            start: status,
            kind: .notification(type: "elicitation_url_dialog"),
            expected: status.isWaitingOrAsking ? status : .askingQuestion
        ))
        rows.append(EventRow(
            label: "other notification \(status.logName) stays",
            start: status,
            kind: .notification(type: "idle"),
            expected: status
        ))
    }
    return rows
}()

let postToolRows: [EventRow] = {
    var rows: [EventRow] = [
        EventRow(
            label: "post by waiter waiting -> working",
            start: .waitingPermission,
            kind: .postToolUse,
            expected: .working,
            waiter: .main
        ),
        EventRow(
            label: "post by waiter asking -> working",
            start: .askingQuestion,
            kind: .postToolUse,
            expected: .working,
            waiter: .main
        ),
        EventRow(
            label: "post by other waiting stays",
            start: .waitingPermission,
            kind: .postToolUse,
            expected: .waitingPermission,
            agent: "other",
            waiter: .main
        ),
        EventRow(
            label: "failure by other asking stays",
            start: .askingQuestion,
            kind: .postToolUseFailure,
            expected: .askingQuestion,
            agent: "other",
            waiter: .main
        ),
        EventRow(
            label: "subagent post no agent -> working",
            start: .noAgent,
            kind: .postToolUse,
            expected: .working,
            agent: "a1",
            owner: nil
        ),
        EventRow(
            label: "subagent failure no agent -> working",
            start: .noAgent,
            kind: .postToolUseFailure,
            expected: .working,
            agent: "a1",
            owner: nil
        ),
    ]
    for status in allStatuses where !status.isWaitingOrAsking {
        rows.append(EventRow(
            label: "main post \(status.logName) -> working",
            start: status,
            kind: .postToolUse,
            expected: .working
        ))
        rows.append(EventRow(
            label: "main failure \(status.logName) -> working",
            start: status,
            kind: .postToolUseFailure,
            expected: .working
        ))
    }
    for status: AgentStatus in [.ready, .working, .done, .failed] {
        rows.append(EventRow(
            label: "subagent post \(status.logName) stays",
            start: status,
            kind: .postToolUse,
            expected: status,
            agent: "a1"
        ))
        rows.append(EventRow(
            label: "subagent failure \(status.logName) stays",
            start: status,
            kind: .postToolUseFailure,
            expected: status,
            agent: "a1"
        ))
    }
    return rows
}()

let stopRows: [EventRow] = {
    var rows: [EventRow] = []
    for status in allStatuses {
        rows.append(EventRow(
            label: "stop \(status.logName) -> done",
            start: status,
            kind: .stop(hasBackgroundTasks: false),
            expected: .done
        ))
        rows.append(EventRow(
            label: "stopFailure \(status.logName) -> failed",
            start: status,
            kind: .stopFailure,
            expected: .failed
        ))
        rows.append(EventRow(
            label: "interrupt \(status.logName) -> ready",
            start: status,
            kind: .interrupt,
            expected: .ready
        ))
        rows.append(EventRow(
            label: "sessionEnd \(status.logName) -> no agent",
            start: status,
            kind: .sessionEnd,
            expected: .noAgent
        ))
        let stopWithTasks: AgentStatus
        if status.isWaitingOrAsking {
            stopWithTasks = status
        } else {
            stopWithTasks = .working
        }
        rows.append(EventRow(
            label: "stop with tasks \(status.logName)",
            start: status,
            kind: .stop(hasBackgroundTasks: true),
            expected: status.isWaitingOrAsking ? .working : stopWithTasks,
            waiter: status.isWaitingOrAsking ? .main : nil
        ))
    }
    rows.append(EventRow(
        label: "stop with tasks keeps subagent wait",
        start: .waitingPermission,
        kind: .stop(hasBackgroundTasks: true),
        expected: .waitingPermission,
        waiter: .subagent("a1")
    ))
    rows.append(EventRow(
        label: "stop with tasks keeps subagent question",
        start: .askingQuestion,
        kind: .stop(hasBackgroundTasks: true),
        expected: .askingQuestion,
        waiter: .subagent("a1")
    ))
    return rows
}()

let subagentIgnoredRows: [EventRow] = {
    let kinds: [HookEvent.Kind] = [
        .sessionStart(source: "startup"),
        .userPromptSubmit,
        .stop(hasBackgroundTasks: false),
        .stopFailure,
        .interrupt,
        .sessionEnd,
    ]
    var rows: [EventRow] = []
    for status in allStatuses {
        for kind in kinds {
            rows.append(EventRow(
                label: "subagent \(kindLog(kind)) \(status.logName) stays",
                start: status,
                kind: kind,
                expected: status,
                agent: "a1"
            ))
        }
    }
    return rows
}()

let keyRows: [KeyRow] = {
    var rows: [KeyRow] = []
    for key: PaneKey in [.submit, .escape, .digit] {
        rows.append(KeyRow(
            label: "waiting \(String(describing: key)) -> working",
            start: .waitingPermission,
            action: .key(key),
            expected: .working,
            waiter: .main
        ))
    }
    rows.append(KeyRow(
        label: "waiting other stays",
        start: .waitingPermission,
        action: .key(.other),
        expected: .waitingPermission,
        waiter: .main
    ))
    rows.append(KeyRow(
        label: "asking escape -> working",
        start: .askingQuestion,
        action: .key(.escape),
        expected: .working,
        waiter: .main
    ))
    for key: PaneKey in [.submit, .digit] {
        rows.append(KeyRow(
            label: "asking \(String(describing: key)) stays",
            start: .askingQuestion,
            action: .key(key),
            expected: .askingQuestion,
            waiter: .main
        ))
    }
    for key: PaneKey in [.submit, .escape, .digit, .other] {
        rows.append(KeyRow(
            label: "done \(String(describing: key)) -> ready",
            start: .done,
            action: .key(key),
            expected: .ready
        ))
        for status: AgentStatus in [.noAgent, .ready, .working, .failed] {
            rows.append(KeyRow(
                label: "\(status.logName) \(String(describing: key)) stays",
                start: status,
                action: .key(key),
                expected: status
            ))
        }
    }
    rows.append(KeyRow(label: "viewed done -> ready", start: .done, action: .viewed, expected: .ready))
    for status in allStatuses where status != .done {
        rows.append(KeyRow(
            label: "viewed \(status.logName) stays",
            start: status,
            action: .viewed,
            expected: status
        ))
    }
    rows.append(KeyRow(label: "gone no agent stays", start: .noAgent, action: .processGone, expected: .noAgent))
    for status in allStatuses where status != .noAgent {
        rows.append(KeyRow(
            label: "gone \(status.logName) -> no agent",
            start: status,
            action: .processGone,
            expected: .noAgent
        ))
    }
    return rows
}()

private func event(_ kind: HookEvent.Kind, session: String = "s1", agent: String? = nil) -> HookEvent {
    HookEvent(sessionID: session, agentID: agent, kind: kind)
}

private func kindLog(_ kind: HookEvent.Kind) -> String {
    HookEvent(sessionID: "s", agentID: nil, kind: kind).logName
}

@Test func twoWaitersNeedTwoAnswers() {
    var pane = PaneAgent(status: .working, ownerSession: "s1")
    _ = pane.apply(event: event(.permissionRequest(toolName: "Bash", permissionMode: nil), agent: "a1"))
    _ = pane.apply(event: event(.preToolUse(toolName: "AskUserQuestion")))
    #expect(pane.answered(by: "a2", stillWaiting: false) == .unchanged)
    #expect(pane.answered(by: nil, stillWaiting: true) == .unchanged)
    #expect(pane.status == .askingQuestion)
    _ = pane.answered(by: nil, stillWaiting: false)
    #expect(pane.status == .waitingPermission)
    _ = pane.answered(by: "a1", stillWaiting: false)
    #expect(pane.status == .working)
}

@Test func aToolOfOneAgentDoesNotHideTheOtherWait() {
    var pane = PaneAgent(status: .working, ownerSession: "s1")
    for agent in ["a1", "a2"] {
        _ = pane.apply(event: event(.permissionRequest(toolName: "Bash", permissionMode: nil), agent: agent))
    }
    _ = pane.apply(event: event(.postToolUse, agent: "a1"))
    #expect(pane.status == .waitingPermission)
    _ = pane.apply(event: event(.postToolUse, agent: "a2"))
    #expect(pane.status == .working)
}
