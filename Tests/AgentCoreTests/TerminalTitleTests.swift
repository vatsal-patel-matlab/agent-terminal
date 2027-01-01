import AgentCore
import Testing

@Test(arguments: [
    ("◐ Shop work", "Shop work"),
    ("✳ Claude Code", "Claude Code"),
    ("⠂ Fix login", "Fix login"),
    ("Shop work", "Shop work"),
    ("◐Shop", "◐Shop"),
    ("🚀 launch", "🚀 launch"),
    ("◐", "◐"),
    ("", ""),
])
func removesOnlyClaudesMovingSymbol(title: String, expected: String) {
    #expect(TerminalTitle.withoutActivitySymbol(title) == expected)
}
