import AgentCore
import Foundation
import Testing

private let worktree = "/Users/me/shop"

private func event(
    _ name: String, tool: String, input: [String: Any] = [:], extra: [String: Any] = [:]
) throws -> HookEvent {
    var object: [String: Any] = [
        "session_id": "s",
        "hook_event_name": name,
        "tool_name": tool,
        "tool_input": input,
        "tool_use_id": "t1",
    ]
    extra.forEach { object[$0.key] = $0.value }
    let data = try JSONSerialization.data(withJSONObject: object)
    return try #require(HookEvent.parse(data))
}

@Test func everyToolKind() throws {
    let cases: [(String, [String: Any], ToolStep.Kind)] = [
        ("Read", ["file_path": "\(worktree)/src/a.ts"], .read),
        ("Grep", ["pattern": "TODO"], .search),
        ("Glob", ["pattern": "**/*.ts"], .search),
        ("Edit", ["file_path": "\(worktree)/src/Checkout.tsx"], .edit),
        ("Write", ["file_path": "\(worktree)/src/a.ts"], .edit),
        ("NotebookEdit", ["file_path": "\(worktree)/n.ipynb"], .edit),
        ("Bash", ["command": "npm test"], .run),
        ("Agent", ["description": "Find APIs"], .agent),
        ("WebFetch", ["url": "https://example.com/docs"], .web),
        ("WebSearch", ["query": "swift"], .web),
        ("AskUserQuestion", [:], .wait),
    ]
    for (tool, input, kind) in cases {
        let line = ToolStep.line(
            from: try event("PostToolUse", tool: tool, input: input),
            worktree: worktree, finished: true, failed: false
        )
        #expect(line.kind == kind)
        #expect(!line.text.isEmpty)
    }
    let edited = ToolStep.line(
        from: try event("PostToolUse", tool: "Edit", input: ["file_path": "\(worktree)/src/Checkout.tsx"]),
        worktree: worktree, finished: true, failed: false
    )
    #expect(edited.text.contains("src/Checkout.tsx"))
    #expect(!edited.text.contains(worktree))
    let ran = ToolStep.line(
        from: try event("PostToolUse", tool: "Bash", input: ["command": "npm test"]),
        worktree: worktree, finished: true, failed: false
    )
    #expect(ran.text.contains("npm test"))
    let fetch = ToolStep.line(
        from: try event("PostToolUse", tool: "WebFetch", input: ["url": "https://example.com/docs"]),
        worktree: worktree, finished: true, failed: false
    )
    #expect(fetch.text.contains("example.com"))
}

@Test func unknownToolIsFine() throws {
    let line = ToolStep.line(
        from: try event("PostToolUse", tool: "BrandNewTool"),
        worktree: worktree, finished: true, failed: false
    )
    #expect(line.kind == .other)
    #expect(line.text.contains("BrandNewTool"))
}

@Test func brokenFieldsAreFine() throws {
    let data = try JSONSerialization.data(withJSONObject: [
        "session_id": "s",
        "hook_event_name": "PostToolUse",
        "tool_name": ["Bash"],
        "tool_input": "nope",
        "tool_use_id": 12,
        "duration_ms": "fast",
        "error": ["x"],
    ] as [String: Any])
    let parsed = try #require(HookEvent.parse(data))
    let line = ToolStep.line(from: parsed, worktree: worktree, finished: true, failed: false)
    #expect(line.kind == .other)
    #expect(!line.text.isEmpty)

    let missing = try event("PreToolUse", tool: "Bash", input: [:])
    let running = ToolStep.line(from: missing, worktree: nil, finished: false, failed: false)
    #expect(running.kind == .run)
}

@Test func contentsAreNeverKept() throws {
    let secret = "SECRET_FILE_BODY_SHOULD_NOT_BE_KEPT"
    let parsed = try event(
        "PostToolUse", tool: "Write",
        input: [
            "file_path": "\(worktree)/src/a.ts",
            "content": secret,
            "old_string": secret,
            "new_string": secret,
        ],
        extra: ["tool_response": ["stdout": secret, "content": secret]]
    )
    #expect(parsed.tool.filePath?.contains("src/a.ts") == true)
    #expect(parsed.tool.command == nil)
    let dumped = [
        parsed.tool.name, parsed.tool.command, parsed.tool.filePath, parsed.tool.path,
        parsed.tool.pattern, parsed.tool.url, parsed.tool.query, parsed.tool.toolDescription,
        parsed.tool.error, parsed.lastMessage, parsed.promptText,
    ].compactMap { $0 }.joined()
    #expect(!dumped.contains(secret))
    let line = ToolStep.line(from: parsed, worktree: worktree, finished: true, failed: false)
    #expect(!line.text.contains(secret))
}

@Test func failedBashKeepsOnlyTheFirstUsefulLine() throws {
    let parsed = try event(
        "PostToolUseFailure", tool: "Bash",
        input: ["command": "npm test"],
        extra: ["error": "Exit code 1\nCannot find module session\nfull command output here", "duration_ms": 1200]
    )
    #expect(parsed.tool.error == "Cannot find module session")
    #expect(parsed.tool.error?.contains("full command output") != true)
    let line = ToolStep.line(from: parsed, worktree: worktree, finished: true, failed: true)
    #expect(line.kind == .fail)
    #expect(line.text.contains("npm test"))
    #expect(line.text.contains("Cannot find module session"))
}

@Test func textsAreCutAtTheLimit() throws {
    let long = String(repeating: "a", count: ToolStep.textLimit + 40)
    let line = ToolStep.line(
        from: try event("PostToolUse", tool: "Bash", input: ["command": long]),
        worktree: worktree, finished: true, failed: false
    )
    #expect(line.text.count <= ToolStep.textLimit + 4)
    #expect(line.command?.count == ToolStep.textLimit)
}
