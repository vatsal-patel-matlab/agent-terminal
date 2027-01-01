@testable import AgentCore
import Foundation
import Testing

private let accountFolder = "/accounts/one"

private func file(_ url: URL, session: UUID = UUID(), day: Int = 1) -> ClaudeChatFile {
    ClaudeChatFile(
        url: url, session: session, accountFolder: accountFolder, size: 1, changed: Date(timeIntervalSince1970: Double(day) * 86400)
    )
}

private func read(_ lines: [String]) throws -> ClaudeChat? {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("chat-\(UUID().uuidString).jsonl")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(lines.joined(separator: "\n").utf8).write(to: url)
    return ClaudeChatReader.read(file(url))
}

private func user(_ text: String, extra: String = "") -> String {
    #"{"parentUuid":null,\#(extra)"type":"user","message":{"role":"user","content":"\#(text)"},"cwd":"/work/shop","timestamp":"2026-03-01T10:00:00.000Z"}"#
}

private func answer(_ blocks: String) -> String {
    #"{"parentUuid":null,"message":{"role":"assistant","content":[\#(blocks)]},"type":"assistant","cwd":"/work/shop","timestamp":"2026-03-02T10:00:00.000Z"}"#
}

private func chat(title: String, prompt: String = "start", answer: String = "", day: Int = 1) -> ClaudeChat {
    ClaudeChat(
        file: file(URL(fileURLWithPath: "/none")), folder: "/work", date: Date(timeIntervalSince1970: Double(day) * 86400),
        title: title, messages: [.init(prompt, isOwn: true), .init(answer, isOwn: false)]
    )
}

private func titles(_ chats: [ClaudeChat], _ query: String) -> [String] {
    ClaudeChatSearch.matches(in: chats, query: query).map(\.title)
}

@Test func chatHasItsWordsTitleFolderAndDate() throws {
    let chat = try #require(try read([
        user("Paint the\\nfence"),
        answer(#"{"type":"text","text":"Which colour?"}"#),
        #"{"parentUuid":null,"type":"user","message":{"role":"user","content":[{"type":"text","text":"Green"}]}}"#,
        #"{"type":"ai-title","aiTitle":"First"}"#, #"{"type":"ai-title","aiTitle":"Fence"}"#,
        #"{"type":"relocated","relocatedCwd":"/work/garden"}"#,
    ]))
    #expect(chat.title.shown == "Fence")
    #expect(chat.folder == "/work/garden")
    #expect(chat.messages.map(\.shown) == ["Paint the fence", "Which colour?", "Green"])
    #expect(chat.messages.map(\.isOwn) == [true, false, true])
    #expect(chat.date == Date(timeIntervalSince1970: 1_772_445_600))
}

@Test func brokenAndUnknownLinesAreSkipped() throws {
    let chat = try #require(try read([
        "", "not json", #"{"type":"user""#, #"["type","user"]"#, #"{"type":"user","message":7}"#,
        #"{"type":"user","message":{"content":[7,{"type":"text","text":7}]}}"#,
        String(repeating: "x", count: ChatLines.lineLimit + 2 * 1024 * 1024),
        user("Real words"), #"{"type":"ai-title","aiTitle":"  "}"#, #"{"type":"assistant","message":{"content":[{"type":"text","te"#,
    ]))
    #expect(chat.title.shown == "Real words")
    #expect(chat.folder == "/work/shop")
    #expect(chat.messages.count == 1)
}

@Test func onlyWordsOfTheUserAndClaudeAreKept() throws {
    let chat = try #require(try read([
        user("meta", extra: #""isMeta":true,"#), user("side", extra: #""isSidechain":true,"#),
        user("<command-name>/clear</command-name> <command-args></command-args>"),
        user("<system-reminder>hidden</system-reminder> Kept"), user("<b>also kept</b>"),
        #"{"type":"user","message":{"content":[{"type":"tool_result","content":"output"}]}}"#,
        answer(#"{"type":"thinking","thinking":"hm"},{"type":"tool_use","input":{"type":"text","text":"no"}}"#),
        #"{"type":"api-request-blob","message":{"content":[{"type":"text","text":"again"}]}}"#,
    ]))
    #expect(chat.messages.map(\.shown) == ["Kept", "<b>also kept</b>"])
}

@Test func chatWithoutAPromptIsNoChat() throws {
    #expect(try read([answer(#"{"type":"text","text":"Hello"}"#)]) == nil)
    #expect(try read([]) == nil)
}

@Test func everyWordMustOccurInAnyOrderWithoutCapitalsAndAccents() {
    let chats = [chat(title: "Café menu", answer: "Crème prices")]
    #expect(titles(chats, "PRICES cafe") == ["Café menu"])
    #expect(titles(chats, "cafe bread").isEmpty)
}

@Test func phraseThenOwnWordsThenNewestComeFirst() {
    let chats = [
        chat(title: "scattered", answer: "blue and door", day: 9),
        chat(title: "own scattered", prompt: "door is blue", day: 8),
        chat(title: "claude phrase", answer: "a blue door", day: 7),
        chat(title: "old prompt", prompt: "the blue door", day: 1),
        chat(title: "new prompt", prompt: "the Blue\ndoor", day: 2),
    ]
    #expect(titles(chats, "blue door") == ["new prompt", "old prompt", "claude phrase", "own scattered", "scattered"])
}

@Test func emptySearchGivesTheNewestUpToTheLimit() {
    let chats = (1...60).map { chat(title: "\($0)", day: $0) }
    let found = titles(chats, " ")
    #expect(found.count == ClaudeChatSearch.limit)
    #expect(found.first == "60")
}

@Test func snippetIsAroundTheFoundWords() throws {
    let long = String(repeating: "filler ", count: 100)
    let found = ClaudeChatSearch.matches(in: [chat(title: "t", prompt: long + "Zébra crossing " + long)], query: "zebra")
    let snippet = try #require(found.first?.snippet)
    #expect(snippet.contains("Zébra crossing"))
    #expect(snippet.hasPrefix("…") && snippet.hasSuffix("…") && snippet.count < 200)
}

@Test func libraryFindsOnlyChatFilesInProjectFolders() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("chats-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let project = root.appendingPathComponent("projects/shop")
    let id = UUID()
    try FileManager.default.createDirectory(at: project.appendingPathComponent("deeper"), withIntermediateDirectories: true)
    for name in ["\(id).jsonl", "notes.jsonl", "\(UUID()).txt", "deeper/\(UUID()).jsonl"] {
        try Data("{}".utf8).write(to: project.appendingPathComponent(name))
    }
    #expect(ClaudeChatLibrary.files(in: [root.path, root.path + "/missing"]).map(\.session) == [id])
}
