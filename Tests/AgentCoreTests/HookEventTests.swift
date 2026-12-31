import AgentCore
import Foundation
import Testing

@Test(arguments: knownEventSamples)
func readsEveryKnownEvent(sample: EventSample) throws {
    let data = try #require(sample.json.data(using: .utf8))
    let event = try #require(HookEvent.parse(data))
    #expect(event.sessionID == sample.sessionID)
    #expect(event.agentID == sample.agentID)
    #expect(event.kind == sample.kind)
}

@Test func promptAndLastMessageArePassedOnOnce() throws {
    let prompt = try #require(parse([
        "session_id": "abc123",
        "hook_event_name": "UserPromptSubmit",
        "prompt": "Write a function",
    ]))
    #expect(prompt.promptText == "Write a function")
    #expect(prompt.lastMessage == nil)

    let stop = try #require(parse([
        "session_id": "abc123",
        "hook_event_name": "Stop",
        "last_assistant_message": "Shall I continue?",
    ]))
    #expect(stop.lastMessage == "Shall I continue?")
    #expect(stop.promptText == nil)
}

@Test func unknownEventIsNotAnError() throws {
    let data = try json(["session_id": "abc123", "hook_event_name": "Banana"])
    let event = try #require(HookEvent.parse(data))
    #expect(event.kind == .unknown(name: "Banana"))
}

@Test func missingSessionOrNameIsRejected() {
    #expect(HookEvent.parse(Data()) == nil)
    #expect(parse(["hook_event_name": "Stop"]) == nil)
    #expect(parse(["session_id": "abc123"]) == nil)
    #expect(parse(["session_id": "", "hook_event_name": "Stop"]) == nil)
    #expect(parse(["session_id": "abc123", "hook_event_name": ""]) == nil)
    #expect(parse(["session_id": 12, "hook_event_name": "Stop"]) == nil)
    #expect(parse(["session_id": "abc123", "hook_event_name": 12]) == nil)
}

@Test func wrongTypesDoNotCrash() {
    #expect(parse([
        "session_id": "abc123",
        "hook_event_name": "SessionStart",
        "source": 1,
        "agent_id": NSNull(),
        "tool_name": ["Bash"],
        "permission_mode": 0,
        "notification_type": ["permission_prompt"],
        "background_tasks": "yes",
    ])?.kind == .sessionStart(source: nil))
    #expect(parse([
        "session_id": "abc123",
        "hook_event_name": "Stop",
        "background_tasks": NSNull(),
    ])?.kind == .stop(hasBackgroundTasks: false))
}

@Test func brokenJSONAndNonObjectsAreRejected() {
    #expect(HookEvent.parse(Data()) == nil)
    #expect(HookEvent.parse(Data("[]".utf8)) == nil)
    #expect(HookEvent.parse(Data("\"text\"".utf8)) == nil)
    #expect(HookEvent.parse(Data("{\"session_id\":\"abc\"".utf8)) == nil)
    #expect(HookEvent.parse(Data("null".utf8)) == nil)
}

@Test func backgroundTasksMissingEmptyOrWrongType() {
    #expect(parse(["session_id": "abc123", "hook_event_name": "Stop"])?.kind == .stop(hasBackgroundTasks: false))
    #expect(parse([
        "session_id": "abc123",
        "hook_event_name": "Stop",
        "background_tasks": [],
    ])?.kind == .stop(hasBackgroundTasks: false))
    #expect(parse([
        "session_id": "abc123",
        "hook_event_name": "Stop",
        "background_tasks": ["not": "a list"],
    ])?.kind == .stop(hasBackgroundTasks: false))
    #expect(parse([
        "session_id": "abc123",
        "hook_event_name": "Stop",
        "background_tasks": [["id": "1"]],
    ])?.kind == .stop(hasBackgroundTasks: true))
}

@Test(arguments: [
    (["shell"], false), (["monitor", "shell"], false), (["subagent"], true), (["something new"], true),
    (["shell", "subagent"], true),
])
func onlyDevServersAndWatchersAreNotWork(types: [String], isWork: Bool) {
    let event = parse([
        "session_id": "abc123", "hook_event_name": "Stop", "background_tasks": types.map { ["type": $0] },
    ])
    #expect(event?.kind == .stop(hasBackgroundTasks: isWork))
}

@Test func emptyAgentIDMeansMainAgent() {
    let event = parse(["session_id": "abc123", "hook_event_name": "Stop", "agent_id": ""])
    #expect(event?.agentID == nil)
    #expect(event?.isMainAgent == true)
}

@Test func readsShortToolFieldsAndDropsContents() throws {
    let event = try #require(parse([
        "session_id": "abc123",
        "hook_event_name": "PreToolUse",
        "tool_name": "Bash",
        "tool_use_id": "toolu_1",
        "tool_input": [
            "command": "npm test",
            "description": "Run tests",
            "content": "SECRET",
            "old_string": "SECRET",
            "new_string": "SECRET",
        ],
    ]))
    #expect(event.tool.name == "Bash")
    #expect(event.tool.useID == "toolu_1")
    #expect(event.tool.command == "npm test")
    #expect(event.tool.toolDescription == "Run tests")
    #expect(event.failureKind == nil)
}

@Test func readsFailureAndStopFailureError() throws {
    let failed = try #require(parse([
        "session_id": "abc123",
        "hook_event_name": "PostToolUseFailure",
        "tool_name": "Bash",
        "tool_use_id": "toolu_1",
        "duration_ms": 12,
        "error": "Exit code 1\nCannot find module",
        "tool_input": ["command": "npm test"],
    ]))
    #expect(failed.tool.durationMs == 12)
    #expect(failed.tool.error == "Cannot find module")
    #expect(failed.failureKind == nil)

    let stop = try #require(parse([
        "session_id": "abc123",
        "hook_event_name": "StopFailure",
        "error": "rate_limit",
        "error_details": "429 Too Many Requests",
    ]))
    #expect(stop.failureKind == "rate_limit")
    #expect(stop.tool.error == nil)
}

@Test func brokenToolFieldsDoNotCrash() {
    let event = parse([
        "session_id": "abc123",
        "hook_event_name": "PostToolUse",
        "tool_name": 1,
        "tool_use_id": ["x"],
        "duration_ms": "slow",
        "error": ["no"],
        "tool_input": ["command": 9, "file_path": NSNull(), "path": true],
    ])
    #expect(event?.kind == .postToolUse)
    #expect(event?.tool.name == nil)
    #expect(event?.tool.useID == nil)
    #expect(event?.tool.command == nil)
    #expect(event?.tool.durationMs == nil)
}

struct EventSample: Sendable {
    let json: String
    let sessionID: String
    let agentID: String?
    let kind: HookEvent.Kind
}

let knownEventSamples: [EventSample] = [
    EventSample(
        json: """
        {"session_id":"abc123","transcript_path":"/Users/.../projects/.../00893aaf-19fa-41d2-8238-13269b9b3ca0.jsonl","cwd":"/Users/...","hook_event_name":"SessionStart","source":"resume","model":"claude-opus-5"}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .sessionStart(source: "resume")
    ),
    EventSample(
        json: """
        {"session_id":"abc123","transcript_path":"/Users/.../projects/.../file.jsonl","cwd":"/Users/...","permission_mode":"default","hook_event_name":"UserPromptSubmit","prompt":"Write a function"}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .userPromptSubmit
    ),
    EventSample(
        json: """
        {"session_id":"abc123","prompt_id":"550e8400-e29b-41d4-a716-446655440000","cwd":"/home/user/my-project","permission_mode":"default","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"npm test"}}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .preToolUse(toolName: "Bash")
    ),
    EventSample(
        json: """
        {"session_id":"abc123","cwd":"/Users/...","permission_mode":"default","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -rf node_modules"}}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .permissionRequest(toolName: "Bash", permissionMode: "default")
    ),
    EventSample(
        json: """
        {"session_id":"abc123","cwd":"/Users/...","hook_event_name":"Notification","message":"Claude needs your permission","notification_type":"permission_prompt"}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .notification(type: "permission_prompt")
    ),
    EventSample(
        json: """
        {"session_id":"abc123","cwd":"/Users/...","permission_mode":"default","hook_event_name":"PostToolUse","tool_name":"Write","tool_input":{"file_path":"/path/to/file.txt"},"tool_response":{"filePath":"/path/to/file.txt"}}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .postToolUse
    ),
    EventSample(
        json: """
        {"session_id":"abc123","cwd":"/Users/...","permission_mode":"default","hook_event_name":"PostToolUseFailure","tool_name":"Bash","error":"Exit code 1","is_interrupt":false}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .postToolUseFailure
    ),
    EventSample(
        json: """
        {"session_id":"abc123","cwd":"/Users/...","permission_mode":"default","hook_event_name":"Stop","stop_hook_active":true,"background_tasks":[{"id":"task-001","type":"shell"}],"session_crons":[]}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .stop(hasBackgroundTasks: false)
    ),
    EventSample(
        json: """
        {"session_id":"abc123","cwd":"/Users/...","hook_event_name":"StopFailure","error":"rate_limit","error_details":"429 Too Many Requests"}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .stopFailure
    ),
    EventSample(
        json: """
        {"session_id":"abc123","cwd":"/Users/...","permission_mode":"default","hook_event_name":"Interrupt","source":"user","reason":"stop","via":"terminal"}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .interrupt
    ),
    EventSample(
        json: """
        {"session_id":"abc123","cwd":"/Users/...","hook_event_name":"SessionEnd","reason":"other"}
        """,
        sessionID: "abc123",
        agentID: nil,
        kind: .sessionEnd
    ),
]

private func parse(_ object: [String: Any]) -> HookEvent? {
    guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
    return HookEvent.parse(data)
}

private func json(_ object: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: object)
}
