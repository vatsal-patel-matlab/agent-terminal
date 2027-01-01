import AgentCore
import Foundation
import Testing

private func parse(_ words: String...) -> Result<BrowserCommand, BrowserCommand.Problem> {
    BrowserCommand.parse(Data(words.map { "\($0)\0" }.joined().utf8))
}

private func isRefused(_ result: Result<BrowserCommand, BrowserCommand.Problem>) -> Bool {
    if case .failure = result { return true }
    return false
}

@Test func readsEveryCommand() throws {
    let url = try #require(URL(string: "http://localhost:3000"))
    #expect(parse("open", "localhost:3000") == .success(.open(url)))
    #expect(parse("read") == .success(.read))
    #expect(parse("click", "e3") == .success(.click("e3")))
    #expect(parse("press", "Enter") == .success(.press("Enter")))
    #expect(parse("wait", "Saved") == .success(.wait("Saved", seconds: BrowserCommand.defaultWait)))
    #expect(parse("wait", "Saved", "2.5") == .success(.wait("Saved", seconds: 2.5)))
    #expect(parse("eval", "1+1") == .success(.evaluate("1+1")))
    #expect(parse("screenshot") == .success(.screenshot))
    #expect(parse("console") == .success(.console))
    #expect(parse("back") == .success(.back))
    #expect(parse("reload") == .success(.reload))
    #expect(isRefused(parse("close")), "The browser belongs to the user")
    #expect(BrowserCommand.parse(Data()) == .success(.help))
}

@Test func wordsKeepSpacesLinesAndEmptyText() {
    #expect(parse("fill", "#a", "two words\n\"and\" a line 🙂") == .success(.fill("#a", text: "two words\n\"and\" a line 🙂")))
    #expect(parse("fill", "#a", "") == .success(.fill("#a", text: "")))
}

@Test func refusesBrokenCommands() {
    #expect(isRefused(parse("nonsense")))
    #expect(isRefused(parse("click")))
    #expect(isRefused(parse("open", "file:///etc/passwd")))
    #expect(isRefused(parse("open", "javascript:alert(1)")))
    for seconds in ["0", "-1", "46", "nan", "inf", "soon"] { #expect(isRefused(parse("wait", "a", seconds))) }
    #expect(isRefused(BrowserCommand.parse(Data([0xFF, 0xFE, 0]))))
}

@Test func addressesGetTheRightScheme() {
    let expected = [
        "localhost:3000/a?b=1": "http://localhost:3000/a?b=1", "127.0.0.1:8080": "http://127.0.0.1:8080",
        "[::1]:3000": "http://[::1]:3000", "app.localhost": "http://app.localhost", "devbox:3000": "http://devbox:3000",
        "example.com": "https://example.com", " https://example.com/x ": "https://example.com/x",
        "http://example.com": "http://example.com",
    ]
    for (typed, url) in expected { #expect(BrowserAddress.url(from: typed)?.absoluteString == url) }
    for text in ["", "word", "two words", "file:///etc/passwd", "ftp://example.com", "http://", "mailto:a@b.com"] {
        #expect(BrowserAddress.url(from: text) == nil)
    }
}

@Test func theAddressBarSearchesForWords() {
    #expect(BrowserAddress.urlOrSearch(from: "swift & macs")?.absoluteString == "https://www.google.com/search?q=swift%20%26%20macs")
    #expect(BrowserAddress.urlOrSearch(from: "localhost")?.absoluteString == "http://localhost")
    #expect(BrowserAddress.urlOrSearch(from: "file:///etc/passwd") == nil)
    #expect(BrowserAddress.urlOrSearch(from: "  ") == nil)
}

@Test func expressionsGiveTheirValue() {
    #expect(BrowserCommand.functionBody(for: "document.title") == "return (document.title\n)")
    #expect(BrowserCommand.functionBody(for: "return 1") == "return 1")
    #expect(BrowserCommand.functionBody(for: "let a = 1; return a") == "let a = 1; return a")
}

@Test func theIntroductionFitsInOneHookReply() {
    let text = BrowserCommand.introduction(program: "/Apps With Space/agent-terminal")
    #expect(text.contains(#"/Apps\ With\ Space/agent-terminal browser"#))
    #expect(text.count < 10_000)
}

@Test func oneAgentAtATimeUsesTheBrowser() {
    let first = PaneID(), second = PaneID(), start = Date(timeIntervalSince1970: 0)
    var turn = BrowserTurn()
    let took = [
        turn.take(by: first, at: start), turn.take(by: second, at: start + 1),
        turn.take(by: first, at: start + 20), turn.take(by: second, at: start + 31),
        turn.take(by: second, at: start + 20 + BrowserTurn.idleLimit),
    ]
    #expect(took == [true, false, true, false, true])
    turn.end(for: first)
    let firstWaits = turn.take(by: first, at: start + 51)
    #expect(!firstWaits)
    turn.end(for: second)
    let firstGoesOn = turn.take(by: first, at: start + 51)
    #expect(firstGoesOn)
}
