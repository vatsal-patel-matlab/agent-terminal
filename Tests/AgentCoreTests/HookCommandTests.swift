import AgentCore
import Foundation
import Testing

private func canAnswer(_ entry: ClaudeHooks.Entry) -> Bool {
    entry.command.contains(AgentTerminalHook.canAnswerHeader)
}

/// Runs the real hook command. `reply` is what the app sends back; nil means the app is not there.
private func run(_ entry: ClaudeHooks.Entry, reply: String?) throws -> (output: String, status: Int32) {
    let folder = URL(fileURLWithPath: "/tmp/at-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let socket = folder.appendingPathComponent("s").path
    let server = Process()
    if let reply {
        let replyFile = folder.appendingPathComponent("reply")
        try Data(reply.utf8).write(to: replyFile)
        server.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        server.arguments = ["-l", "-U", socket]
        server.standardInput = try FileHandle(forReadingFrom: replyFile)
        server.standardOutput = FileHandle.nullDevice
        try server.run()
        for _ in 0 ..< 200 where !FileManager.default.fileExists(atPath: socket) { usleep(10_000) }
    }
    defer { if server.isRunning { server.terminate() } }
    let hook = Process()
    let output = Pipe()
    hook.executableURL = URL(fileURLWithPath: "/bin/sh")
    hook.arguments = ["-c", entry.command]
    hook.environment = ["AGENT_TERMINAL_SOCK": socket, "AGENT_TERMINAL_PANE": "p"]
    hook.standardInput = FileHandle.nullDevice
    hook.standardOutput = output
    hook.standardError = output
    try hook.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    hook.waitUntilExit()
    return (String(decoding: data, as: UTF8.self), hook.terminationStatus)
}

private func http(_ status: String, _ body: String) -> String {
    "HTTP/1.1 \(status)\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
}

/// At the start of a session the app tells Claude about its browser.
private func givesContext(_ entry: ClaudeHooks.Entry) -> Bool {
    entry.event == "SessionStart"
}

@Test(arguments: ClaudeHooks.entries.indices)
func onlyAnsweringHooksPrintTheReply(index: Int) throws {
    let entry = ClaudeHooks.entries[index]
    let result = try run(entry, reply: http("200 OK", "{\"a\":1}"))
    #expect(result.output == (canAnswer(entry) || givesContext(entry) ? "{\"a\":1}" : ""))
    #expect(result.status == 0)
}

@Test func theHookIsSilentWithoutTheAppAndAfterAnError() throws {
    for entry in ClaudeHooks.entries where canAnswer(entry) || givesContext(entry) || entry.event == "Stop" {
        for reply in [nil, http("400 Bad Request", "oops"), http("200 OK", "")] {
            let result = try run(entry, reply: reply)
            #expect(result.output.isEmpty)
            #expect(result.status == 0)
        }
    }
}

@Test func onlyAnsweringHooksMayWaitLong() throws {
    let text = try ClaudeHooks.applyingConnection(to: "{}")
    let root = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    let hooks = try #require(root["hooks"] as? [String: [[String: Any]]])
    for (_, groups) in hooks {
        for group in groups {
            let hook = try #require((group["hooks"] as? [[String: Any]])?.first)
            let command = try #require(hook["command"] as? String)
            let words = command.split(separator: " ").map(String.init)
            let position = try #require(words.firstIndex(of: "--max-time"))
            let curlLimit = try #require(Int(words[position + 1]))
            let timeout = try #require(hook["timeout"] as? Int)
            let answers = command.contains(AgentTerminalHook.canAnswerHeader)
            #expect(curlLimit < timeout)
            #expect((timeout > 60) == answers)
            #expect(answers == command.contains("X-Agent-Can-Answer: 1"))
        }
    }
}

@Test func entriesThatCannotAnswerAreOutdated() throws {
    let stop = try #require(ClaudeHooks.entries.first { $0.event == "Stop" }).command
    let connected = try ClaudeHooks.applyingConnection(to: #"{"model":"x"}"#)
    var root = try #require(try JSONSerialization.jsonObject(with: Data(connected.utf8)) as? [String: Any])
    var hooks = try #require(root["hooks"] as? [String: Any])
    hooks["PermissionRequest"] = [["hooks": [["type": "command", "command": stop, "timeout": 5] as [String: Any]]]]
    root["hooks"] = hooks
    let old = String(decoding: try JSONSerialization.data(withJSONObject: root), as: UTF8.self)
    #expect(try ClaudeHooks.state(of: old) == .outdated)
    let updated = try ClaudeHooks.applyingConnection(to: old)
    #expect(try ClaudeHooks.state(of: updated) == .connected)
    #expect(updated.contains("\"model\": \"x\""))
}
