import AgentCore
import Foundation
import Testing

@Test func lineNumbers() {
    let files = DiffParser.parse("""
        diff --git a/a.txt b/a.txt
        --- a/a.txt
        +++ b/a.txt
        @@ -1,2 +1,3 @@
         line1
         line2
        +changed

        """)
    #expect(files.count == 1)
    #expect(files[0].hunks[0].lines[0].oldNumber == 1)
    #expect(files[0].hunks[0].lines[0].newNumber == 1)
    #expect(files[0].hunks[0].lines[2].kind == .added)
    #expect(files[0].hunks[0].lines[2].newNumber == 3)
    #expect(files[0].added == 1)
}

@Test func newDeletedRenamedAndEmptyFiles() {
    let files = DiffParser.parse("""
        diff --git a/new.txt b/new.txt
        new file mode 100644
        --- /dev/null
        +++ b/new.txt
        @@ -0,0 +1 @@
        +new
        diff --git a/gone.txt b/gone.txt
        deleted file mode 100644
        --- a/gone.txt
        +++ /dev/null
        @@ -1 +0,0 @@
        -gone
        diff --git a/a.txt b/b.txt
        similarity index 100%
        rename from a.txt
        rename to b.txt

        """)
    #expect(files.map(\.change) == [.added, .deleted, .renamed])
    #expect(files[2].path == "b.txt")
    #expect(files[2].oldPath == "a.txt")
}

@Test func noLineBreakAtTheEnd() {
    let files = DiffParser.parse("""
        diff --git a/nonl.txt b/nonl.txt
        --- /dev/null
        +++ b/nonl.txt
        @@ -0,0 +1 @@
        +no-nl
        \\ No newline at end of file

        """)
    #expect(files[0].hunks[0].lines.count == 1)
    #expect(files[0].hunks[0].lines[0].text == "no-nl")
}

@Test func binaryFile() {
    let files = DiffParser.parse("""
        diff --git a/bin.dat b/bin.dat
        new file mode 100644
        Binary files /dev/null and b/bin.dat differ

        """)
    #expect(files[0].isBinary)
    #expect(files[0].path == "bin.dat")
}

@Test func linesThatLookLikeHeaders() {
    let files = DiffParser.parse("""
        diff --git a/a.txt b/a.txt
        --- a/a.txt
        +++ b/a.txt
        @@ -1 +1,2 @@
         keep
        +diff --git a/fake b/fake

        """)
    #expect(files.count == 1)
    #expect(files[0].hunks[0].lines[1].text == "diff --git a/fake b/fake")
}

@Test func quotedFileNames() {
    let files = DiffParser.parse("""
        diff --git "a/file with \\"quote\\".txt" "b/file with \\"quote\\".txt"
        --- /dev/null
        +++ "b/file with \\"quote\\".txt"
        @@ -0,0 +1 @@
        +q

        """)
    #expect(files[0].path == "file with \"quote\".txt")
}

@Test func cutOffDiff() {
    let files = DiffParser.parse("""
        diff --git a/a.txt b/a.txt
        --- a/a.txt
        +++ b/a.txt
        @@ -1,2 +1,2 @@
         line1
        """)
    #expect(files.count == 1)
    #expect(files[0].hunks[0].lines.count == 1)
}

@Test func hiddenCharactersAreShown() {
    let hidden = "a\u{200B}b"
    let files = DiffParser.parse("""
        diff --git a/a.txt b/a.txt
        --- a/a.txt
        +++ b/a.txt
        @@ -1 +1 @@
        -\(hidden)
        +ok

        """)
    #expect(files[0].hunks[0].lines[0].text.contains("U+200B"))
}

@Test func reviewMessageAndChangedCode() {
    let comment = ReviewComment(
        path: "src/Login.tsx", startLine: 13, endLine: 13, side: .new,
        code: "return <Form form={form} />", body: "Show an error if the email is empty"
    )
    let same = ReviewComments.message(comments: [comment], currentCode: { _ in comment.code })
    #expect(same.contains("Review comments on your changes. Please address each one."))
    #expect(same.contains("1. src/Login.tsx, line 13 (new)"))
    #expect(same.contains("This code has changed") == false)
    let changed = ReviewComments.message(comments: [comment], currentCode: { _ in "other" })
    #expect(changed.contains("This code has changed"))
}

@Test func deletedLinesSayOld() {
    let comment = ReviewComment(
        path: "old.txt", startLine: 1, endLine: 1, side: .old, code: "gone", body: "why"
    )
    let message = ReviewComments.message(comments: [comment], currentCode: { _ in "gone" })
    #expect(message.contains("(old)"))
}

@Test func codeWithFencesStaysInside() {
    let comment = ReviewComment(
        path: "a.md", startLine: 1, endLine: 1, side: .new, code: "```\ninner\n```", body: "fix"
    )
    let message = ReviewComments.message(comments: [comment], currentCode: { _ in comment.code })
    #expect(message.contains("````"))
}

@Test func tooLongIsRefused() {
    #expect(ReviewComments.tooLong(String(repeating: "a", count: QueueText.promptLimit + 1)))
    #expect(ReviewComments.tooLong("short") == false)
}

@Test func windowsLineEndsAreSeparateLines() {
    let files = DiffParser.parse(
        "diff --git a/a.txt b/a.txt\n--- a/a.txt\n+++ b/a.txt\n@@ -1,2 +1,2 @@\n a\r\n-b\r\n+c\r\n"
    )
    #expect(files.first?.hunks.first?.lines.map(\.text) == ["a", "b", "c"])
}

@Test func accentsInQuotedNamesAreRead() {
    let files = DiffParser.parse(#"""
        diff --git "a/caf\303\251.txt" "b/caf\303\251.txt"
        --- "a/caf\303\251.txt"
        +++ "b/caf\303\251.txt"
        @@ -1 +1 @@
        -a
        +b

        """#)
    #expect(files.first?.path == "café.txt")
}
