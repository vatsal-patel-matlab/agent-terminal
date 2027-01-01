import AgentCore
import Foundation
import Testing

@Test func readsARequestInOnePiece() {
    var reader = HookRequestReader()
    let body = #"{"session_id":"s","hook_event_name":"Stop"}"#
    let result = reader.append(httpRequest(body: body, pane: "pane-1"))
    guard case .complete(let paneID, let data, _) = result else {
        Issue.record("expected complete, got \(result)")
        return
    }
    #expect(paneID == "pane-1")
    #expect(String(data: data, encoding: .utf8) == body)
}

@Test func readsARequestByteByByte() {
    var reader = HookRequestReader()
    let body = #"{"session_id":"s","hook_event_name":"Stop"}"#
    let data = httpRequest(body: body, pane: "pane-2")
    var result = HookRequestReader.Result.needMore
    for byte in data {
        result = reader.append(Data([byte]))
        if case .complete = result { break }
        if case .bad = result { break }
    }
    guard case .complete(let paneID, let received, _) = result else {
        Issue.record("expected complete, got \(result)")
        return
    }
    #expect(paneID == "pane-2")
    #expect(String(data: received, encoding: .utf8) == body)
}

@Test func emojiCutInHalfSurvives() throws {
    let emoji = Data("😀".utf8)
    let body = "{\"session_id\":\"s\",\"hook_event_name\":\"Stop\",\"note\":\"😀\"}"
    let data = httpRequest(body: body, pane: "pane-3")
    let emojiStart = try #require(data.range(of: emoji)).lowerBound
    let splitAt = data.distance(from: data.startIndex, to: data.index(emojiStart, offsetBy: 2))
    var reader = HookRequestReader()
    #expect(reader.append(Data(data.prefix(splitAt))) == .needMore)
    let result = reader.append(Data(data.dropFirst(splitAt)))
    guard case .complete(_, let received, _) = result else {
        Issue.record("expected complete, got \(result)")
        return
    }
    #expect(String(data: received, encoding: .utf8) == body)
}

@Test func rejectsBadContentLength() {
    #expect(status(of: request(headers: [
        "X-Agent-Tab": "pane",
        "Content-Length": "abc",
    ], body: "{}")) == 400)
    #expect(status(of: request(headers: [
        "X-Agent-Tab": "pane",
        "Content-Length": "-1",
    ], body: "{}")) == 400)
    #expect(status(of: request(headers: [
        "X-Agent-Tab": "pane",
        "Content-Length": "+4",
    ], body: "{}")) == 400)
    var doubled = "POST /agent-terminal-hook HTTP/1.1\r\n"
    doubled += "X-Agent-Tab: pane\r\n"
    doubled += "Content-Length: 2\r\n"
    doubled += "Content-Length: 2\r\n\r\n{}"
    #expect(status(of: Data(doubled.utf8)) == 400)
    #expect(status(of: request(headers: [
        "X-Agent-Tab": "pane",
        "Transfer-Encoding": "chunked",
        "Content-Length": "2",
    ], body: "{}")) == 400)
    #expect(status(of: request(headers: ["X-Agent-Tab": "pane"], body: "{}")) == 400)
}

@Test func rejectsTooLargeBodyBeforeReadingIt() {
    let tooBig = AgentTerminalHook.maxBodyBytes + 1
    let header = request(headers: [
        "X-Agent-Tab": "pane",
        "Content-Length": "\(tooBig)",
    ], body: "")
    var reader = HookRequestReader()
    let result = reader.append(header)
    #expect(result == .bad(status: 413))
}

@Test func rejectsWrongPathOrMethod() {
    #expect(status(of: request(method: "GET", path: "/agent-terminal-hook", headers: [
        "X-Agent-Tab": "pane",
        "Content-Length": "0",
    ], body: "")) == 400)
    #expect(status(of: request(path: "/wrong", headers: [
        "X-Agent-Tab": "pane",
        "Content-Length": "0",
    ], body: "")) == 400)
}

@Test func browserCommandsAreKeptApartFromHooks() {
    var reader = HookRequestReader()
    let result = reader.append(request(path: AgentTerminalHook.browserPath, headers: [
        "X-Agent-Tab": "pane", "X-Agent-Can-Answer": "1", "Content-Length": "4",
    ], body: "read"))
    #expect(result == .browser(paneID: "pane", body: Data("read".utf8)))
}

@Test func rejectsEndlessHeaders() {
    let junk = Data(repeating: 65, count: AgentTerminalHook.maxHeaderBytes + 1)
    var reader = HookRequestReader()
    #expect(reader.append(junk) == .bad(status: 400))
}

@Test func rejectsMissingPaneHeader() {
    #expect(status(of: request(headers: [
        "Content-Length": "2",
    ], body: "{}")) == 400)
}

@Test func extraBytesAfterBodyAreIgnored() {
    let body = "{}"
    var data = httpRequest(body: body, pane: "pane-4")
    data.append(contentsOf: Data("TRAILING".utf8))
    var reader = HookRequestReader()
    guard case .complete(let paneID, let received, _) = reader.append(data) else {
        Issue.record("expected complete")
        return
    }
    #expect(paneID == "pane-4")
    #expect(String(data: received, encoding: .utf8) == body)
}

@Test func headerNameMatchingIgnoresCase() {
    var reader = HookRequestReader()
    let result = reader.append(request(headers: [
        "x-agent-tab": "Pane-X",
        "content-length": "2",
    ], body: "{}"))
    guard case .complete(let paneID, _, _) = result else {
        Issue.record("expected complete, got \(result)")
        return
    }
    #expect(paneID == "Pane-X")
}

private func httpRequest(body: String, pane: String) -> Data {
    request(headers: [
        "X-Agent-Tab": pane,
        "Content-Length": "\(body.utf8.count)",
    ], body: body)
}

private func request(
    method: String = "POST",
    path: String = "/agent-terminal-hook",
    headers: [String: String],
    body: String
) -> Data {
    var text = "\(method) \(path) HTTP/1.1\r\n"
    for (name, value) in headers {
        text += "\(name): \(value)\r\n"
    }
    text += "\r\n"
    text += body
    return Data(text.utf8)
}

private func status(of data: Data) -> Int? {
    var reader = HookRequestReader()
    if case .bad(let status) = reader.append(data) {
        return status
    }
    return nil
}

@Test(arguments: [("1", true), ("0", false), ("true", false), ("11", false), ("", false), (nil, false)])
func onlyTheExactHeaderMeansCanAnswer(value: String?, expected: Bool) {
    var headers = ["X-Agent-Tab": "pane", "Content-Length": "2"]
    headers["X-Agent-Can-Answer"] = value
    var reader = HookRequestReader()
    #expect(reader.append(request(headers: headers, body: "{}"))
        == .complete(paneID: "pane", body: Data("{}".utf8), canAnswer: expected))
}
