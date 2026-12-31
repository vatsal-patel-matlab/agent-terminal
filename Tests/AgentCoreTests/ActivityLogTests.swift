import AgentCore
import Foundation
import Testing

private let pane = PaneID()
private let t0 = Date(timeIntervalSince1970: 1_000_000)
private let worktree = "/Users/me/shop"

private func hook(
    _ name: String, tool: String? = nil, id: String? = nil, input: [String: Any] = [:],
    extra: [String: Any] = [:]
) throws -> HookEvent {
    var object: [String: Any] = ["session_id": "s", "hook_event_name": name]
    if let tool { object["tool_name"] = tool }
    if let id { object["tool_use_id"] = id }
    if !input.isEmpty { object["tool_input"] = input }
    extra.forEach { object[$0.key] = $0.value }
    let data = try JSONSerialization.data(withJSONObject: object)
    return try #require(HookEvent.parse(data))
}

private func apply(_ log: inout ActivityLog, _ event: HookEvent, at time: Date) {
    log.apply(pane: pane, event: event, at: time, worktree: worktree)
}

private extension ActivityLog {
    /// Every step of every turn, newest first.
    func timeline(of pane: PaneID) -> [Entry] {
        let state = activity(of: pane)
        return Self.grouped(Array((state.entries + state.open.values).reversed()))
    }
}

@Test func startAndEndBelongTogether() throws {
    var log = ActivityLog()
    apply(&log, try hook("PreToolUse", tool: "Bash", id: "toolu_1", input: ["command": "npm test"]), at: t0)
    #expect(log.openTools(of: pane).count == 1)
    apply(
        &log,
        try hook("PostToolUse", tool: "Bash", id: "toolu_1", input: ["command": "npm test"], extra: ["duration_ms": 1400]),
        at: t0.addingTimeInterval(2)
    )
    #expect(log.openTools(of: pane).isEmpty)
    let lines = log.timeline(of: pane)
    #expect(lines.count == 1)
    #expect(lines[0].kind == .run)
    #expect(lines[0].toolUseID == "toolu_1")
    #expect(lines[0].open == false)
    #expect(lines[0].durationMs == 1400)
}

@Test func endWithoutStart() throws {
    var log = ActivityLog()
    apply(
        &log,
        try hook("PostToolUse", tool: "Read", id: "toolu_old", input: ["file_path": "\(worktree)/a.ts"]),
        at: t0
    )
    let lines = log.timeline(of: pane)
    #expect(lines.count == 1)
    #expect(lines[0].kind == .read)
    #expect(lines[0].open == false)
}

@Test func interruptEndsOpenSteps() throws {
    var log = ActivityLog()
    apply(&log, try hook("PreToolUse", tool: "Bash", id: "a", input: ["command": "sleep 9"]), at: t0)
    apply(&log, try hook("PreToolUse", tool: "Read", id: "b", input: ["file_path": "\(worktree)/a.ts"]), at: t0)
    #expect(log.openTools(of: pane).count == 2)
    apply(&log, try hook("Interrupt"), at: t0.addingTimeInterval(1))
    #expect(log.openTools(of: pane).isEmpty)
    let lines = log.timeline(of: pane)
    #expect(lines.contains { $0.isStatus })
    #expect(lines.filter { !$0.isStatus }.allSatisfy { !$0.open })
}

@Test func parallelTools() throws {
    var log = ActivityLog()
    apply(&log, try hook("PreToolUse", tool: "Read", id: "r1", input: ["file_path": "\(worktree)/a.ts"]), at: t0)
    apply(&log, try hook("PreToolUse", tool: "Grep", id: "g1", input: ["pattern": "TODO"]), at: t0)
    #expect(Set(log.openTools(of: pane).compactMap(\.toolUseID)) == ["r1", "g1"])
    apply(&log, try hook("PostToolUse", tool: "Grep", id: "g1", input: ["pattern": "TODO"]), at: t0.addingTimeInterval(1))
    #expect(log.openTools(of: pane).map(\.toolUseID) == ["r1"])
    apply(
        &log, try hook("PostToolUse", tool: "Read", id: "r1", input: ["file_path": "\(worktree)/a.ts"]),
        at: t0.addingTimeInterval(2)
    )
    #expect(log.openTools(of: pane).isEmpty)
    #expect(log.activity(of: pane).entries.count == 2)
}

@Test func sameKindIsGrouped() throws {
    var log = ActivityLog()
    apply(&log, try hook("PostToolUse", tool: "Read", id: "1", input: ["file_path": "\(worktree)/a.ts"]), at: t0)
    apply(
        &log, try hook("PostToolUse", tool: "Read", id: "2", input: ["file_path": "\(worktree)/b.ts"]),
        at: t0.addingTimeInterval(1)
    )
    apply(
        &log, try hook("PostToolUse", tool: "Edit", id: "3", input: ["file_path": "\(worktree)/c.ts"]),
        at: t0.addingTimeInterval(2)
    )
    let lines = log.timeline(of: pane)
    #expect(lines.count == 2)
    #expect(lines[0].kind == .edit)
    #expect(lines[1].kind == .read)
    #expect(lines[1].grouped.count == 2)
}

@Test func oldEntriesAreDropped() throws {
    var log = ActivityLog()
    for index in 0..<(ActivityLog.entryLimit + 5) {
        apply(
            &log,
            try hook("PostToolUse", tool: "Read", id: "id\(index)", input: ["file_path": "\(worktree)/f\(index).ts"]),
            at: t0.addingTimeInterval(TimeInterval(index))
        )
    }
    #expect(log.activity(of: pane).entries.count == ActivityLog.entryLimit)
    log.remove(pane: pane)
    #expect(log.activity(of: pane).entries.isEmpty)
}

@Test func pulseSlots() throws {
    var log = ActivityLog()
    apply(
        &log, try hook("PostToolUse", tool: "Read", id: "r", input: ["file_path": "\(worktree)/a.ts"]),
        at: t0
    )
    let slots = log.pulse(of: pane, now: t0.addingTimeInterval(10))
    #expect(slots.count == ActivityLog.pulseSlots)
    #expect(slots.last == .read)
    #expect(slots.dropLast().allSatisfy { $0 == .quiet })
    let later = log.pulse(of: pane, now: t0.addingTimeInterval(ActivityLog.windowSeconds + 30))
    #expect(later.allSatisfy { $0 == .quiet })
}

@Test func failureWinsInASlot() throws {
    var log = ActivityLog()
    apply(
        &log, try hook("PostToolUse", tool: "Read", id: "r", input: ["file_path": "\(worktree)/a.ts"]),
        at: t0
    )
    apply(
        &log,
        try hook(
            "PostToolUseFailure", tool: "Bash", id: "b", input: ["command": "npm test"],
            extra: ["error": "Exit code 1\nboom"]
        ),
        at: t0.addingTimeInterval(5)
    )
    let slots = log.pulse(of: pane, now: t0.addingTimeInterval(10))
    #expect(slots.last == .fail)
}

@Test func subagentStepsAreIndented() throws {
    var log = ActivityLog()
    apply(&log, try hook("PreToolUse", tool: "Agent", id: "ag", input: ["description": "help"]), at: t0)
    apply(
        &log, try hook("PostToolUse", tool: "Agent", id: "ag", input: ["description": "help"]),
        at: t0.addingTimeInterval(1)
    )
    var sub = try hook("PostToolUse", tool: "Read", id: "sr", input: ["file_path": "\(worktree)/a.ts"])
    let data = try JSONSerialization.data(withJSONObject: [
        "session_id": "s", "hook_event_name": "PostToolUse", "tool_name": "Read",
        "tool_use_id": "sr", "agent_id": "helper",
        "tool_input": ["file_path": "\(worktree)/a.ts"],
    ] as [String: Any])
    sub = try #require(HookEvent.parse(data))
    apply(&log, sub, at: t0.addingTimeInterval(2))
    let lines = log.timeline(of: pane)
    #expect(lines.contains { $0.kind == .agent && $0.isStatus })
    #expect(lines.contains { $0.indent == 1 && $0.kind == .read })
}

@Test func closingPaneDeletesEntries() throws {
    var log = ActivityLog()
    apply(&log, try hook("UserPromptSubmit"), at: t0)
    #expect(!log.timeline(of: pane).isEmpty)
    log.remove(pane: pane)
    #expect(log.timeline(of: pane).isEmpty)
}

@Test func onlyStopFinishesATurn() throws {
    var log = ActivityLog()
    apply(&log, try hook("Stop"), at: t0)
    #expect(log.activity(of: pane).finishedLastTurn)
    for name in ["UserPromptSubmit", "Interrupt", "StopFailure"] {
        apply(&log, try hook("Stop"), at: t0)
        apply(&log, try hook(name), at: t0)
        #expect(!log.activity(of: pane).finishedLastTurn)
    }
}

@Test func helperHasOneLine() throws {
    var log = ActivityLog()
    apply(&log, try hook("PreToolUse", tool: "Agent", id: "ag"), at: t0)
    #expect(log.timeline(of: pane).count == 1)
    apply(&log, try hook("PostToolUse", tool: "Agent", id: "ag", extra: ["duration_ms": 1400]), at: t0)
    #expect(log.timeline(of: pane).count == 1)
    #expect(log.timeline(of: pane).first?.durationMs == 1400)
    // An old connection sends only the end.
    apply(&log, try hook("PostToolUse", tool: "Agent", id: "other"), at: t0)
    #expect(log.activity(of: pane).entries.count == 2)
}
