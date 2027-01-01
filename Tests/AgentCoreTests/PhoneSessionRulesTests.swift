import Foundation
import Testing
@testable import AgentCore

private let now = Date(timeIntervalSince1970: 1_000_000)

// MARK: Guard

/// A worktree in a temporary folder, with a link that leads out of it.
private final class Folder {
    let root: String
    let worktree: String

    init() throws {
        root = NSTemporaryDirectory() + "agent-phone-\(UUID().uuidString)"
        worktree = root + "/tree"
        try FileManager.default.createDirectory(atPath: worktree + "/src", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: worktree + "/out", withDestinationPath: root)
        try FileManager.default.createSymbolicLink(atPath: worktree + "/broken", withDestinationPath: root + "/none")
    }

    deinit { try? FileManager.default.removeItem(atPath: root) }

    func denial(_ tool: String, _ input: [String: Any]) throws -> String? {
        let body = try JSONSerialization.data(withJSONObject: ["tool_name": tool, "cwd": worktree, "tool_input": input])
        return PhoneGuard.denial(body: body, worktree: worktree)
    }
}

@Test(arguments: [
    "git push", "git push origin main", "/usr/bin/git push", "GIT PUSH", "git -C /x push", "git -c a=b push --force",
    "A=1 git push", "env git push", "sh -c 'git push'", "true && git push", "true;git push", "git p\"us\"h", "git pu\\\nsh",
    "$(git push)", "`git push`", "git send-pack x", "git-push", "gh pr merge 1", "/usr/local/bin/gh api x", "true|gh auth token",
    "alias.x=!git push",
])
func pushAndGhAreDenied(_ command: String) throws {
    #expect(try Folder().denial("Bash", ["command": command]) != nil)
}

@Test(arguments: ["git status", "npm test", "grep ghost a.txt", "echo push", "ls", "cat high.txt"])
func normalCommandsAreNotDenied(_ command: String) throws {
    #expect(try Folder().denial("Bash", ["command": command]) == nil)
}

@Test func editsStayInTheWorktree() throws {
    let folder = try Folder()
    for path in ["a.txt", "src/new/b.txt", folder.worktree + "/c.txt", "src/../d.txt"] {
        #expect(try folder.denial("Write", ["file_path": path]) == nil, "\(path)")
    }
    for path in ["../a.txt", "/etc/hosts", "~/a", "out/a.txt", "broken", "", folder.root + "/tree2/a", "src/../../a",
                 ".git", ".git/config", "sub/.GIT/hooks/x", ".claude/settings.json", ".claude/settings.local.json", ".claude/hooks/a.sh"] {
        #expect(try folder.denial("Edit", ["file_path": path]) != nil, "\(path)")
    }
    #expect(try folder.denial("NotebookEdit", ["notebook_path": "../a.ipynb"]) != nil)
    #expect(try folder.denial("Write", [:]) != nil)
}

@Test func unknownToolsAndBrokenInputAreDenied() throws {
    let folder = try Folder()
    #expect(try folder.denial("Read", ["file_path": "/x"]) == nil)
    #expect(try folder.denial("mcp__x__y", [:]) != nil)
    #expect(try folder.denial("Bash", ["command": "ls", "dangerouslyDisableSandbox": true]) != nil)
    #expect(try folder.denial("Bash", [:]) != nil)
    for body in ["", "[]", "{", #"{"tool_name":"Read"}"#] {
        #expect(PhoneGuard.denial(body: Data(body.utf8), worktree: folder.worktree) != nil)
    }
}

@Test(arguments: ["https://github.com", "https://API.github.com/x", "https://github.com./", "https://raw.githubusercontent.com/a", "nonsense"])
func gitHubPagesAreDenied(_ url: String) throws {
    #expect(try Folder().denial("WebFetch", ["url": url]) != nil)
    #expect(try Folder().denial("WebFetch", ["url": "https://example.com/github.com"]) == nil)
}

@Test func theGuardOnlyDenies() throws {
    #expect(PhoneGuard.reply(nil).isEmpty)
    let text = String(decoding: PhoneGuard.reply("no"), as: UTF8.self)
    #expect(text.contains("deny") && !text.contains("allow"))
}

// MARK: Settings

@Test func settingsHoldEveryLimit() throws {
    let data = try #require(PhoneClaudeSettings.file(token: "abc", worktree: "/p/w", gitFolder: "/p/.git", privateFolder: "/a b"))
    let settings = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let sandbox = try #require(settings["sandbox"] as? [String: Any])
    #expect(sandbox["enabled"] as? Bool == true)
    #expect(sandbox["failIfUnavailable"] as? Bool == true)
    #expect(sandbox["allowUnsandboxedCommands"] as? Bool == false)
    let files = try #require(sandbox["filesystem"] as? [String: Any])
    #expect(Set(files["denyWrite"] as? [String] ?? []).isSuperset(of: ["/p/.git", "/p/w/.git", "/a b"]))
    #expect((sandbox["network"] as? [String: Any])?["strictAllowlist"] as? Bool == true)
    let hooks = try #require(settings["hooks"] as? [String: [[String: Any]]])
    let guards = (hooks["PreToolUse"] ?? []).flatMap { $0["hooks"] as? [[String: Any]] ?? [] }.filter { $0["onFailure"] as? String == "block" }
    #expect(guards.count == 1)
    #expect((guards.first?["command"] as? String)?.hasSuffix("|| true") == false)
}

@Test func unsafePathsGiveNoSettings() {
    #expect(PhoneClaudeSettings.file(token: "a\"", worktree: "/w", gitFolder: "/g", privateFolder: "/p") == nil)
    #expect(PhoneClaudeSettings.file(token: "a", worktree: "w", gitFolder: "/g", privateFolder: "/p") == nil)
    #expect(PhoneClaudeSettings.command(settingsPath: "/a\nb", instructionsPath: nil) == nil)
    let command = PhoneClaudeSettings.command(settingsPath: "/a b/it's", instructionsPath: nil)
    #expect(command?.contains(#"'/a b/it'\''s'"#) == true)
}

@Test func excludedCommandsStopTheStart() {
    #expect(PhoneClaudeSettings.refusal(userSettings: nil) == nil)
    #expect(PhoneClaudeSettings.refusal(userSettings: Data("{}".utf8)) == nil)
    for text in [#"{"sandbox":{"excludedCommands":["git *"]}}"#, #"{"sandbox":{"excludedCommands":"x"}}"#, #"{"sandbox":1}"#, "", "{"] {
        #expect(PhoneClaudeSettings.refusal(userSettings: Data(text.utf8)) != nil, "\(text)")
    }
}

// MARK: Prompts, away, chat

@Test(arguments: ["!ls", " !ls", "\n\t!ls", "/clear", "  /x", "\u{1B}!ls", "\u{200B}!ls", "！ls", "", "  ", "\u{200B}"])
func dangerousPromptsAreRefused(_ text: String) {
    #expect(PhonePrompt.problem(text) != nil)
}

@Test func normalPromptsPass() {
    #expect(PhonePrompt.problem("Fix a/b! now") == nil)
    #expect(PhonePrompt.problem(String(repeating: "a", count: 20_001)) != nil)
}

@Test func awayNeedsAPhoneAndAnEmptyChair() {
    func away(_ phone: Date?, _ locked: Bool, _ idle: TimeInterval) -> Bool {
        PhoneAway.isAway(lastPhoneAt: phone, isLocked: locked, idleSeconds: idle, now: now)
    }
    #expect(away(now, true, 0))
    #expect(away(now, false, 60))
    #expect(!away(now, false, 59))
    #expect(!away(nil, true, 999))
    #expect(!away(now.addingTimeInterval(-601), true, 999))
}

@Test func anAwayUserGetsTheRequestThoughTheTabIsOnScreen() throws {
    let body = Data(#"{"session_id":"s","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"ls"}}"#.utf8)
    let event = try #require(HookEvent.parse(body))
    var situation = HoldRule.Situation(canAnswer: true, isAccepted: true, isOnScreen: true, heldCount: 0)
    #expect(HoldRule.content(of: event, body: body, in: situation) == nil)
    situation.isAway = true
    #expect(HoldRule.content(of: event, body: body, in: situation) != nil)
    situation.canAnswer = false
    #expect(HoldRule.content(of: event, body: body, in: situation) == nil)
}

private func said(_ index: Int, _ text: String) -> HookEvent {
    HookEvent(sessionID: "s", agentID: nil, kind: .messageDisplay(PhoneMessagePart(messageID: "m", index: index, isFinal: false, delta: text)))
}

@Test func lateTextIsPutInOrderAndNotRepeated() {
    var chat = PhoneTranscript()
    chat.apply(HookEvent(sessionID: "s", agentID: nil, kind: .userPromptSubmit, promptText: "hi"), at: now)
    chat.apply(said(1, "two"), at: now)
    chat.apply(HookEvent(sessionID: "s", agentID: nil, kind: .stop(hasBackgroundTasks: false), lastMessage: "one\ntwo"), at: now)
    chat.apply(said(0, "one\n"), at: now)
    #expect(chat.items.map(\.text) == ["hi", "one\ntwo"])
}

@Test func theLastMessageFillsInMissingText() {
    var chat = PhoneTranscript()
    chat.apply(HookEvent(sessionID: "s", agentID: nil, kind: .stop(hasBackgroundTasks: false), lastMessage: "done"), at: now)
    chat.apply(HookEvent(sessionID: "s", agentID: "helper", kind: .stop(hasBackgroundTasks: false), lastMessage: "no"), at: now)
    #expect(chat.items.map(\.text) == ["done"])
}

@Test func theHookReaderFindsThePhoneMark() {
    var reader = HookRequestReader()
    let head = "POST /agent-terminal-hook HTTP/1.1\r\nX-Agent-Tab: a\r\nX-Agent-Guard: 1\r\nX-Agent-Phone: t\r\nContent-Length: 0\r\n\r\n"
    _ = reader.append(Data(head.utf8))
    #expect(reader.phone == PhoneHookMark(token: "t", isGuard: true))
}
