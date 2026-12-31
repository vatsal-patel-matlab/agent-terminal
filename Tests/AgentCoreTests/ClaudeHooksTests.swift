import AgentCore
import Foundation
import Testing

@Test func addsToEmptyObject() throws {
    let text = try ClaudeHooks.applyingConnection(to: "{}")
    #expect(try ClaudeHooks.state(of: text) == .connected)
    #expect(text.contains(AgentTerminalHook.marker))
    #expect(AgentTerminalHook.requestPath.contains(AgentTerminalHook.marker))
    for entry in ClaudeHooks.entries {
        #expect(text.contains("\"\(entry.event)\""))
        if let matcher = entry.matcher {
            #expect(text.contains(matcher))
        }
    }
}

@Test func addsNextToExistingHooks() throws {
    let start = """
    {
      "permissions": {
        "allow": [
          "Bash"
        ]
      },
      "hooks": {
        "SessionStart": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo start-a"
              }
            ]
          },
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo start-b"
              }
            ]
          }
        ],
        "PreToolUse": [
          {
            "matcher": "Bash",
            "hooks": [
              {
                "type": "command",
                "command": "echo pre"
              }
            ]
          }
        ],
        "PostToolUse": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo post"
              }
            ]
          }
        ],
        "PostToolUseFailure": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo fail"
              }
            ]
          }
        ]
      }
    }
    """
    let text = try ClaudeHooks.applyingConnection(to: start)
    #expect(text.contains("echo start-a"))
    #expect(text.contains("echo start-b"))
    #expect(text.contains("echo pre"))
    #expect(text.contains("echo post"))
    #expect(text.contains("echo fail"))
    #expect(try ClaudeHooks.state(of: text) == .connected)
    let sessionStart = try #require(slice(text, after: "\"SessionStart\":", before: "\"UserPromptSubmit\""))
    #expect(sessionStart.range(of: "echo start-b")!.lowerBound < sessionStart.range(of: AgentTerminalHook.marker)!.lowerBound)
}

@Test func keepsKeyOrderNumbersSlashesAndUnicode() throws {
    let start = """
    {
      "α-key": "café",
      "path": "src/app/main.swift",
      "version": 1.5,
      "count": 10,
      "hooks": {}
    }
    """
    let text = try ClaudeHooks.applyingConnection(to: start)
    #expect(text.contains("\"α-key\": \"café\""))
    #expect(text.contains("\"path\": \"src/app/main.swift\""))
    #expect(text.contains("\"version\": 1.5"))
    #expect(text.contains("\"count\": 10"))
    let alpha = try #require(text.range(of: "α-key"))
    let path = try #require(text.range(of: "\"path\""))
    #expect(alpha.lowerBound < path.lowerBound)
}

@Test func keepsFinalNewline() throws {
    let withNewline = try ClaudeHooks.applyingConnection(to: "{}\n")
    #expect(withNewline.hasSuffix("\n"))
    let without = try ClaudeHooks.applyingConnection(to: "{}")
    #expect(!without.hasSuffix("\n"))
}

@Test func connectingTwiceChangesNothing() throws {
    let once = try ClaudeHooks.applyingConnection(to: "{}")
    let twice = try ClaudeHooks.applyingConnection(to: once)
    #expect(once == twice)
}

@Test func outdatedEntriesAreReplaced() throws {
    let outdated = """
    {
      "hooks": {
        "Stop": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "curl http://localhost/agent-terminal-hook",
                "timeout": 1
              }
            ]
          }
        ]
      }
    }
    """
    #expect(try ClaudeHooks.state(of: outdated) == .outdated)
    let text = try ClaudeHooks.applyingConnection(to: outdated)
    #expect(try ClaudeHooks.state(of: text) == .connected)
    #expect(!text.contains("timeout\": 1"))
}

@Test func disconnectAfterConnectGivesTheSameText() throws {
    let start = """
    {
      "model": "opus",
      "hooks": {
        "SessionStart": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo hi"
              }
            ]
          }
        ]
      }
    }
    """
    let connected = try ClaudeHooks.applyingConnection(to: start)
    let disconnected = try ClaudeHooks.removingConnection(from: connected)
    #expect(disconnected == start)
}

@Test func disconnectKeepsUserHooks() throws {
    let start = """
    {
      "hooks": {
        "Stop": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo mine"
              },
              {
                "type": "command",
                "command": "curl --unix-socket x http://localhost/agent-terminal-hook"
              }
            ]
          }
        ]
      }
    }
    """
    let text = try ClaudeHooks.removingConnection(from: start)
    #expect(text.contains("echo mine"))
    #expect(!text.contains(AgentTerminalHook.marker))
}

@Test func disconnectWithNothingOfOurs() throws {
    let start = """
    {
      "hooks": {
        "Stop": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "echo mine"
              }
            ]
          }
        ]
      }
    }
    """
    #expect(try ClaudeHooks.removingConnection(from: start) == start)
}

@Test func oldConnectionIsOutdated() throws {
    let connected = try ClaudeHooks.applyingConnection(to: "{}")
    #expect(try ClaudeHooks.state(of: connected) == .connected)
    var root = try #require(try JSONSerialization.jsonObject(with: Data(connected.utf8)) as? [String: Any])
    var hooks = try #require(root["hooks"] as? [String: Any])
    let groups = try #require(hooks["PreToolUse"] as? [[String: Any]])
    hooks["PreToolUse"] = groups.filter { ($0["matcher"] as? String) != "^(?!AskUserQuestion$)" }
    root["hooks"] = hooks
    let old = String(decoding: try JSONSerialization.data(withJSONObject: root), as: UTF8.self)
    #expect(try ClaudeHooks.state(of: old) == .outdated)
}

@Test func questionHasOneEntry() throws {
    let questions = ClaudeHooks.entries.filter { $0.event == "PreToolUse" && $0.matcher == "AskUserQuestion" }
    #expect(questions.count == 1)
    #expect(questions[0].command.contains(AgentTerminalHook.canAnswerHeader))
    let others = ClaudeHooks.entries.filter {
        $0.event == "PreToolUse" && $0.matcher == "^(?!AskUserQuestion$)"
    }
    #expect(others.count == 1)
    #expect(!others[0].command.contains(AgentTerminalHook.canAnswerHeader))
    #expect(others[0].command.contains("-o /dev/null"))
}

private func slice(_ text: String, after: String, before: String) -> String? {
    guard let start = text.range(of: after), let end = text.range(of: before) else { return nil }
    return String(text[start.upperBound..<end.lowerBound])
}
