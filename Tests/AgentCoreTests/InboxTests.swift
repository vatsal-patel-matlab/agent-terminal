import AgentCore
import Foundation
import Testing

private let pane = PaneID(), otherPane = PaneID()
private let free = HoldRule.Situation(canAnswer: true, isAccepted: true, isOnScreen: false, heldCount: 0)

private func hold(_ fields: [String: Any], _ situation: HoldRule.Situation = free) throws -> HeldRequest.Content? {
    var object = fields
    object["session_id"] = "s"
    let body = try JSONSerialization.data(withJSONObject: object)
    return HoldRule.content(of: try #require(HookEvent.parse(body)), body: body, in: situation)
}

private func permission(_ tool: String, mode: String = "default") -> [String: Any] {
    ["hook_event_name": "PermissionRequest", "tool_name": tool, "tool_input": ["command": "ls"],
     "permission_mode": mode, "cwd": "/a"]
}

private func question(_ text: String = "Tea?", _ labels: [String] = ["Yes", "No"], several: Bool = false) -> [String: Any] {
    ["question": text, "header": "h", "options": labels.map { ["label": $0, "description": "d"] }, "multiSelect": several]
}

private func held(_ pane: PaneID, session: String = "s", agent: String? = nil) -> HeldRequest {
    HeldRequest(pane: pane, sessionID: session, agentID: agent, arrivedAt: Date(timeIntervalSince1970: 0),
                content: .tool(ToolRequest(toolName: "Bash", input: ["command": "ls"], folder: nil)))
}

private func object(_ data: Data?) throws -> [String: Any] {
    let root = try JSONSerialization.jsonObject(with: try #require(data)) as? [String: Any]
    return try #require(root?["hookSpecificOutput"] as? [String: Any])
}

@Test func everyHoldRow() throws {
    let bash = permission("Bash")
    #expect(try hold(bash) == .tool(ToolRequest(toolName: "Bash", input: ["command": "ls"], folder: "/a")))
    for change: WritableKeyPath<HoldRule.Situation, Bool> in [\.canAnswer, \.isAccepted, \.isOnScreen] {
        var situation = free
        situation[keyPath: change].toggle()
        #expect(try hold(bash, situation) == nil)
    }
    var full = free
    full.heldCount = 49
    #expect(try hold(bash, full) != nil)
    full.heldCount = 50
    #expect(try hold(bash, full) == nil)
    #expect(try hold(permission("Bash", mode: "dontAsk")) == nil)
    #expect(try hold(permission("ExitPlanMode")) == nil)
    #expect(try hold(permission("AskUserQuestion")) == nil)
    #expect(try hold(["hook_event_name": "PermissionRequest"]) == nil)
    #expect(try hold(["hook_event_name": "Stop"]) == nil)
    let ask: [String: Any] = ["hook_event_name": "PreToolUse", "tool_name": "AskUserQuestion"]
    #expect(try hold(ask.merging(["tool_input": ["questions": [question()]]]) { $1 }) != nil)
    #expect(try hold(ask) == nil)
    #expect(try hold(["hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": ["command": "ls"]]) == nil)
}

@Test func aRequestCanBeTakenOnce() {
    var requests = HeldRequests()
    let first = held(pane), second = held(otherPane), third = held(pane)
    [first, second, third].forEach { requests.add($0) }
    #expect(requests.list.map(\.id) == [first.id, second.id, third.id])
    #expect(requests.take(second.id) == second)
    #expect(requests.take(second.id) == nil)
    requests.add(second)
    #expect(requests.takeAll(in: pane) == [first, third])
    #expect(requests.list == [second])
}

@Test func onlyTheRightEventsEndARequest() {
    let main = held(pane), sub = held(pane, agent: "a1"), elsewhere = held(otherPane)
    func ended(_ kind: HookEvent.Kind, agent: String? = nil, session: String = "s") -> [UUID] {
        var requests = HeldRequests()
        [main, sub, elsewhere].forEach { requests.add($0) }
        return requests.takeEnded(by: HookEvent(sessionID: session, agentID: agent, kind: kind), in: pane).map(\.id)
    }
    for kind: HookEvent.Kind in [.userPromptSubmit, .stop(hasBackgroundTasks: true), .stopFailure, .interrupt] {
        #expect(ended(kind) == [main.id])
        #expect(ended(kind, agent: "a1").isEmpty)
    }
    #expect(ended(.sessionEnd) == [main.id, sub.id])
    #expect(ended(.sessionStart(source: "clear"), session: "new") == [main.id, sub.id])
    #expect(ended(.postToolUse).isEmpty)
    #expect(ended(.permissionRequest(toolName: "Bash", permissionMode: nil)).isEmpty)
}

@Test func theRepliesHaveOnlyWhatIsNeeded() throws {
    #expect(ClaudeReply.release.isEmpty)
    #expect(try object(ClaudeReply.allow()) as NSDictionary
        == ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow"]])
    #expect(try object(ClaudeReply.deny(reason: " \n"))["decision"] as? [String: String] == ["behavior": "deny"])
    let reason = "say \"no\"\nand 🍵 \\"
    #expect(try object(ClaudeReply.deny(reason: reason))["decision"] as? [String: String]
        == ["behavior": "deny", "message": reason])
}

@Test func theAnswersGoBackWithTheWholeQuestion() throws {
    let input: [String: Any] = ["questions": [question("A?"), question("B?", ["x", "y", "z"], several: true)], "new": 7]
    let form = try #require(QuestionForm(input: input))
    let other = "green \"tea\", hot 🍵"
    let reply = try object(ClaudeReply.answer(form, [.init(other: other), .init(picked: [2, 0], other: "w")]))
    var expected = input
    expected["answers"] = ["A?": other, "B?": "x, z, w"]
    #expect(reply["updatedInput"] as? NSDictionary == expected as NSDictionary)
    #expect(reply["permissionDecision"] as? String == "allow")
}

@Test func anIncompleteAnswerIsNeverSent() throws {
    let form = try #require(QuestionForm(input: ["questions": [question()]]))
    let wrong: [[QuestionForm.Choice]] = [
        [], [.init()], [.init(other: " ")], [.init(picked: [0, 1])], [.init(picked: [0], other: "x")],
        [.init(picked: [2])], [.init(picked: [0]), .init(picked: [0])],
    ]
    for choices in wrong {
        #expect(ClaudeReply.answer(form, choices) == nil)
    }
    #expect(ClaudeReply.answer(form, [.init(picked: [1])]) != nil)
}

@Test func questionsWeCannotShow() {
    let wrongType = question().merging(["header": 1]) { $1 }
    let wrong: [[Any]] = [
        [], (0 ..< 5).map { question("\($0)") }, [question("")], [question("Tea?", [])], [question(), question()],
        [question("Tea?", ["Yes", "Yes"])], [question("Tea?", [""])], [wrongType], ["text"],
    ]
    for questions in wrong {
        #expect(QuestionForm(input: ["questions": questions]) == nil)
    }
    #expect(QuestionForm(input: nil) == nil)
}

@Test func everyFieldIsShown() {
    func parts(_ tool: String, _ input: [String: Any]) -> [ToolRequest.Part] {
        ToolRequest(toolName: tool, input: input, folder: nil).parts
    }
    #expect(parts("Bash", ["command": "ls", "description": "d", "dangerouslyDisableSandbox": true])
        == [.command("ls"), .claudeSays("d"), .otherFields("{\n  \"dangerouslyDisableSandbox\" : true\n}")])
    #expect(parts("Edit", ["file_path": "/a/b", "old_string": "o", "new_string": "n"])
        == [.path("/a/b"), .removed("o"), .added("n")])
    #expect(parts("Write", ["file_path": "/a", "content": "c"]) == [.path("/a"), .added("c")])
    #expect(parts("WebFetch", ["url": "u", "prompt": "p"]) == [.address("u"), .otherFields("{\n  \"prompt\" : \"p\"\n}")])
    #expect(parts("mcp__x", ["path": "a/b"]) == [.otherFields("{\n  \"path\" : \"a/b\"\n}")])
}

@Test func whatCannotBeShownCannotBeAllowed() {
    func canAllow(_ tool: String, _ input: Any?) -> Bool {
        ToolRequest(toolName: tool, input: input, folder: nil).canAllow
    }
    #expect(canAllow("Bash", ["command": String(repeating: "x", count: 199_000)]))
    #expect(!canAllow("Bash", ["command": String(repeating: "x", count: 200_001)]))
    #expect(!canAllow("Bash", "ls"))
    #expect(!canAllow("Bash", nil))
    #expect(!canAllow("Bash", ["command": 1]))
    #expect(!canAllow("Edit", ["file_path": "/a", "old_string": "o"]))
    #expect(canAllow("mcp__x", [String: Any]()))
}

@Test func hiddenCharactersBecomeCodes() {
    #expect(VisibleText.show("rm\u{202E} a\u{200B}\u{00A0}\u{1B}\r") == "rm⟨U+202E⟩ a⟨U+200B⟩⟨U+00A0⟩⟨U+001B⟩⟨U+000D⟩")
    #expect(VisibleText.show("tag\u{E0041}") == "tag⟨U+E0041⟩")
    for plain in ["echo \"a b\"\n\tnext", "naïve हिन्दी 日本 ✅"] {
        #expect(!VisibleText.hasHidden(plain))
        #expect(VisibleText.show(plain) == plain)
    }
    let request = ToolRequest(toolName: "mcp__x", input: ["a\u{200B}": "b\u{2066}"], folder: "/a\u{200B}")
    #expect(request.parts == [.otherFields("{\n  \"a⟨U+200B⟩\" : \"b⟨U+2066⟩\"\n}")])
    #expect(request.folder == "/a⟨U+200B⟩")
}
