import AgentCore
import Foundation
import Testing

private func version(_ text: String) throws -> AppVersion { try #require(AppVersion(text)) }

private func entry(_ tag: String, body: String = "- New", extra: String = "", file: String = "AgentTerminal.zip") -> String {
    #"{"tag_name":"\#(tag)","body":"\#(body)","assets":[{"name":"\#(file)"}]\#(extra)}"#
}

private func read(_ entries: String...) -> [AppRelease]? {
    AppRelease.read(Data("[\(entries.joined(separator: ","))]".utf8))
}

@Test func versionsCompareAsNumbers() throws {
    #expect(try version("0.1.9") < version("0.1.10"))
    #expect(try version("0.9.9") < version("1.0.0"))
    #expect(try !(version("0.1.2") < version("0.1.2")))
}

@Test(arguments: ["", "1", "1.2", "1.2.3.4", "1..3", "1.2.x", "-1.2.3", "v1.2.3", "1.2.99999999999999999999"])
func brokenVersionsAreRefused(_ text: String) {
    #expect(AppVersion(text) == nil)
}

@Test func releasesAreNewestFirstWithTheirNotes() throws {
    let releases = try #require(read(entry("v0.1.2"), entry("v0.1.10", body: #"Hello\r\n- One\r\n- Two\n- \n"#)))
    #expect(releases.map(\.version.description) == ["0.1.10", "0.1.2"])
    #expect(releases.first?.notes == ["One", "Two"])
}

@Test func releasesThatCannotBeUsedAreLeftOut() {
    let releases = read(
        entry("v0.1.1", extra: #","draft":true"#), entry("v0.1.2", extra: #","prerelease":true"#),
        entry("v0.1.3", file: "other.zip"), entry("nightly"), "5", "{}", #"{"tag_name":"v0.1.4","assets":7}"#
    )
    #expect(releases == [])
}

@Test func anAnswerThatIsNotAListIsRefused() {
    #expect(AppRelease.read(Data()) == nil)
    #expect(AppRelease.read(Data(#"{"message":"API rate limit exceeded"}"#.utf8)) == nil)
    #expect(AppRelease.read(Data("<html>".utf8)) == nil)
}

@Test func skippedVersionsAreListedToo() throws {
    let releases = try #require(read(entry("v0.1.1"), entry("v0.1.2"), entry("v0.1.3")))
    #expect(try UpdateRule.newer(in: releases, than: version("0.1.1")).map(\.version.description) == ["0.1.3", "0.1.2"])
    #expect(try UpdateRule.newer(in: releases, than: version("0.1.3")).isEmpty)
    #expect(UpdateRule.newer(in: releases, than: nil).isEmpty)
}

@Test func onlyInstalledCopiesReplaceThemselves() {
    let home = "/Users/me"
    #expect(UpdateRule.mayReplace(appPath: "/Applications/AgentTerminal.app", home: home))
    #expect(UpdateRule.mayReplace(appPath: "/Users/me/Applications/AgentTerminal.app", home: home))
    #expect(!UpdateRule.mayReplace(appPath: "/Users/me/code/dist/AgentTerminal.app", home: home))
    #expect(!UpdateRule.mayReplace(appPath: "/Applications/Other/AgentTerminal.app", home: home))
    #expect(!UpdateRule.mayReplace(appPath: "/Applications/debug", home: home))
}
