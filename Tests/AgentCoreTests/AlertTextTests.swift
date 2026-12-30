import AgentCore
import Foundation
import Testing

private func text(_ event: String, _ fields: [String: Any]) -> String? {
    var object = fields
    object["session_id"] = "s"
    object["hook_event_name"] = event
    guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
    return HookEvent.parse(data)?.alertText
}

private func permission(_ tool: String, _ input: Any) -> String? {
    text("PermissionRequest", ["tool_name": tool, "tool_input": input])
}

@Test func theBodySaysWhatClaudeWants() throws {
    #expect(permission("Bash", ["command": "date +%F", "description": "d"]) == "Run: date +%F")
    #expect(permission("Edit", ["file_path": "/a/b/main.swift"]) == "Edit: main.swift")
    #expect(permission("WebFetch", ["url": "https://a.b"]) == "WebFetch: https://a.b")
    #expect(permission("mcp__x__y", ["other": 1]) == "mcp__x__y")
    #expect(permission("ExitPlanMode", ["plan": "secret"])?.contains("secret") == false)
    #expect(text("Stop", ["last_assistant_message": "All good"]) == "All good")
    #expect(text("StopFailure", ["error": "e", "error_details": "details"]) == "details")
    #expect(text("Notification", ["message": "hello", "notification_type": "permission_prompt"]) == "hello")
}

@Test func theFirstQuestionIsShownAndTheRestAreCounted() throws {
    let long = String(repeating: "q", count: 300)
    for event in ["PreToolUse", "PermissionRequest"] {
        let one = text(event, ["tool_name": "AskUserQuestion", "tool_input": ["questions": [["question": "Tea?"]]]])
        #expect(one == "Tea?")
        let many = try #require(text(event, [
            "tool_name": "AskUserQuestion", "tool_input": ["questions": [["question": long], [:], [:]]],
        ]))
        #expect(many.count == AlertText.bodyLimit)
        #expect(many.hasSuffix("… (+2 more)"))
    }
}

@Test func wrongTypesGiveNoText() {
    for wrong: Any in [1, ["a"], NSNull(), "", " \n\t "] {
        #expect(text("Stop", ["last_assistant_message": wrong]) == nil)
        #expect(permission("Bash", ["command": wrong]) == "Bash")
        #expect(text("PreToolUse", ["tool_name": "AskUserQuestion", "tool_input": ["questions": wrong]]) == nil)
    }
    #expect(permission("Bash", "not an object") == "Bash")
}

@Test func spacesAndControlCharactersBecomeOneSpace() {
    #expect(text("Stop", ["last_assistant_message": " a\n\n\tb\u{1b}\u{7}c  "]) == "a b c")
}

@Test func longTextIsCutWithoutBreakingEmoji() throws {
    let family = "👨‍👩‍👧"
    let cut = try #require(text("Stop", ["last_assistant_message": String(repeating: family, count: 400)]))
    #expect(cut == String(repeating: family, count: AlertText.bodyLimit - 1) + "…")
    let huge = try #require(permission("Bash", ["command": String(repeating: "x", count: 1_000_000)]))
    #expect(huge.count == AlertText.bodyLimit)
}

@Test func eventsThatCannotAlertCarryNoText() {
    #expect(text("UserPromptSubmit", ["prompt": "secret"]) == nil)
    #expect(text("PreToolUse", ["tool_name": "Bash", "tool_input": ["command": "secret"]]) == nil)
    #expect(text("PostToolUse", ["tool_input": ["command": "secret"]]) == nil)
}

@Test func thePlaceIsProjectAndTab() {
    #expect(AlertText.place(folder: "/Users/me/hobson", home: "/Users/me", tab: "api") == "hobson · api")
    #expect(AlertText.place(folder: "/Users/me", home: "/Users/me", tab: "api") == "~ · api")
    #expect(AlertText.place(folder: "", home: "/Users/me", tab: "api") == "api")
    let long = AlertText.place(folder: "/a", home: "/", tab: String(repeating: "t", count: 200))
    #expect(long.count == AlertText.placeLimit)
}

@Test func everyAlertStatusHasItsOwnTitle() {
    let titles = [AgentStatus.waitingPermission, .askingQuestion, .done, .failed].compactMap(AlertText.title)
    #expect(Set(titles).count == 4)
    #expect([AgentStatus.noAgent, .ready, .working].compactMap(AlertText.title).isEmpty)
}
