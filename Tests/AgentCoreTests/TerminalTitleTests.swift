import AgentCore
import Testing

@Test(arguments: [
    ("◐ Hobson work", "Hobson work"),
    ("✳ Claude Code", "Claude Code"),
    ("⠂ Fix login", "Fix login"),
    ("Hobson work", "Hobson work"),
    ("◐Hobson", "◐Hobson"),
    ("🚀 launch", "🚀 launch"),
    ("◐", "◐"),
    ("", ""),
])
func removesOnlyClaudesMovingSymbol(title: String, expected: String) {
    #expect(TerminalTitle.withoutActivitySymbol(title) == expected)
}
