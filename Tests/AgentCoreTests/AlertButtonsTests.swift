import AgentCore
import Foundation
import Testing

private let pane = PaneID()

private func heldTool(_ input: [String: Any], tool: String = "Bash") -> HeldRequest {
    HeldRequest(
        pane: pane, sessionID: "s", agentID: nil, arrivedAt: Date(timeIntervalSince1970: 0),
        content: .tool(ToolRequest(toolName: tool, input: input, folder: nil))
    )
}

private func heldQuestion() throws -> HeldRequest {
    let form = try #require(QuestionForm(input: [
        "questions": [[
            "question": "Tea?", "header": "h",
            "options": [["label": "Yes", "description": "d"], ["label": "No", "description": "d"]],
            "multiSelect": false,
        ]],
    ]))
    return HeldRequest(
        pane: pane, sessionID: "s", agentID: nil, arrivedAt: Date(timeIntervalSince1970: 0), content: .question(form)
    )
}

@Test func everyButtonRow() throws {
    let short = heldTool(["command": "touch a.txt"])
    #expect(AlertButtons.kind(status: .waitingPermission, held: short, alertBody: "Run: touch a.txt", previewsHidden: false) == .allowDeny)
    #expect(AlertButtons.kind(status: .waitingPermission, held: heldTool(["command": "touch a.txt\n"]), alertBody: "Run: touch a.txt", previewsHidden: false) == .review)
    #expect(AlertButtons.kind(status: .askingQuestion, held: try heldQuestion(), alertBody: "Tea?", previewsHidden: false) == .answer)
    #expect(AlertButtons.kind(status: .waitingPermission, held: nil, alertBody: "Run: ls", previewsHidden: false) == .none)
    #expect(AlertButtons.kind(status: .done, held: nil, alertBody: "Done", previewsHidden: false) == .reply)
    #expect(AlertButtons.kind(status: .failed, held: nil, alertBody: "err", previewsHidden: false) == .none)
}

@Test func allowOnlyForShortPlainCommands() {
    func allow(_ input: [String: Any], body: String?, hidden: Bool = false, tool: String = "Bash") -> Bool {
        AlertButtons.mayAllow(ToolRequest(toolName: tool, input: input, folder: nil), alertBody: body, previewsHidden: hidden)
    }
    #expect(allow(["command": "ls"], body: "Run: ls"))
    #expect(!allow(["command": "ls"], body: "Run: ls", tool: "Edit"))
    #expect(!allow(["command": "ls", "extra": 1], body: "Run: ls"))
    #expect(!allow(["command": "ls\npwd"], body: "Run: ls pwd"))
    #expect(!allow(["command": "ls\u{200B}"], body: "Run: ls"))
    #expect(!allow(["command": "ls"], body: "Run: ls…"))
    #expect(!allow(["command": "ls"], body: "Run: ls", hidden: true))
}

@Test func eightyCharactersYesEightyOneNo() {
    let eighty = String(repeating: "W", count: 80)
    let eightyOne = String(repeating: "W", count: 81)
    #expect(AlertButtons.mayAllow(
        ToolRequest(toolName: "Bash", input: ["command": eighty], folder: nil),
        alertBody: "Run: \(eighty)", previewsHidden: false
    ))
    #expect(!AlertButtons.mayAllow(
        ToolRequest(toolName: "Bash", input: ["command": eightyOne], folder: nil),
        alertBody: "Run: \(eightyOne)", previewsHidden: false
    ))
}

@Test func cleanedTextMeansReview() {
    #expect(!AlertButtons.mayAllow(
        ToolRequest(toolName: "Bash", input: ["command": "ls"], folder: nil),
        alertBody: "Run: ls and more", previewsHidden: false
    ))
}

@Test func unknownFieldMeansReview() {
    #expect(!AlertButtons.mayAllow(
        ToolRequest(toolName: "Bash", input: ["command": "ls", "dangerouslyDisableSandbox": true], folder: nil),
        alertBody: "Run: ls", previewsHidden: false
    ))
}

@Test func hiddenPreviewsMeanReview() {
    #expect(!AlertButtons.mayAllow(
        ToolRequest(toolName: "Bash", input: ["command": "ls"], folder: nil),
        alertBody: "Run: ls", previewsHidden: true
    ))
}
