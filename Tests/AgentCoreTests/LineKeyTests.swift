import AgentCore
import Testing

@Test(arguments: [
    ("cmd+delete", [0x15]), ("cmd+left", [0x01]), ("cmd+right", [0x05]), ("opt+left", [0x1B, 0x62]), ("opt+right", [0x1B, 0x66]),
] as [(String, [UInt8])])
func macKeysEditTheLine(keys: String, bytes: [UInt8]) throws {
    #expect(LineKey.bytes(for: try #require(Shortcut(text: keys))) == bytes)
}

@Test(arguments: ["delete", "left", "opt+delete", "shift+cmd+delete", "opt+cmd+left", "cmd+up", "cmd+k"])
func otherKeysAreLeftAlone(keys: String) throws {
    #expect(LineKey.bytes(for: try #require(Shortcut(text: keys))) == nil)
}

@Test(arguments: ["cmd+delete", "cmd+left", "cmd+right"])
func noActionCanTakeALineKey(keys: String) throws {
    #expect(ShortcutRules(changed: [:]).problem(with: try #require(Shortcut(text: keys)), for: .inbox) == .reserved)
}
