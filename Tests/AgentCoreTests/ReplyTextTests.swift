import AgentCore
import Testing

@Test func replyIsSplitIntoBlocks() {
    let text = """
    ## Done
    The server runs.
    It uses port 3000.

    - one
      goes on
      - inner
    2. two
    ```bash
    npm  run dev

    ```
    | a | b |
    |---|---|
    """
    #expect(ReplyBlock.parse(text) == [
        .heading("Done"), .paragraph("The server runs.\nIt uses port 3000."),
        .item(marker: "•", level: 0, text: "one\ngoes on"), .item(marker: "•", level: 1, text: "inner"),
        .item(marker: "2.", level: 0, text: "two"), .code("npm  run dev\n"), .code("| a | b |\n|---|---|"),
    ])
}

@Test func oddRepliesAreText() {
    #expect(ReplyBlock.parse("  \n").isEmpty)
    #expect(ReplyBlock.parse("#tag and *stars*") == [.paragraph("#tag and *stars*")])
    #expect(ReplyBlock.parse("```\nnever closed") == [.code("never closed")])
    #expect(ReplyBlock.parse("-") == [.paragraph("-")])
}
