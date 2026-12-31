import AgentCore
import Testing

@Test func plainPathOnlyGetsASpaceAtTheEnd() {
    #expect(DroppedPaths.text(for: ["/tmp/a-b_1.png"]) == "/tmp/a-b_1.png ")
}

@Test func specialCharactersAreEscaped() {
    #expect(DroppedPaths.text(for: ["/tmp/Shot (2)'s.png"]) == "/tmp/Shot\\ \\(2\\)\\'s.png ")
    #expect(DroppedPaths.text(for: ["/tmp/$(id);`id`&.png"]) == "/tmp/\\$\\(id\\)\\;\\`id\\`\\&.png ")
}

@Test func lettersOutsideASCIIStayAsTheyAre() {
    #expect(DroppedPaths.text(for: ["/tmp/1.00\u{202F}PM ü.png"]) == "/tmp/1.00\u{202F}PM\\ ü.png ")
}

@Test func severalPathsAreSeparatedBySpaces() {
    #expect(DroppedPaths.text(for: ["/a.png", "/b c.png"]) == "/a.png /b\\ c.png ")
}

@Test func nothingDroppedGivesNoText() {
    #expect(DroppedPaths.text(for: []) == nil)
}

@Test(arguments: ["\n", "\r", "\u{1B}[201~", "\u{0}", "\u{9B}", "\u{2028}"])
func aNameThatCouldPressReturnOrEndThePasteIsRefused(bad: String) {
    #expect(DroppedPaths.text(for: ["/ok.png", "/tmp/a\(bad)b.png"]) == nil)
}
