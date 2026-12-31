import AgentCore
import Foundation
import Testing

@Test func readsChangedNewAndRenamed() {
    let data = nul([
        "# branch.oid abcdef1234567890",
        "# branch.head worktree-login-page",
        "1 .M N... 100644 100644 100644 aaa bbb PLAN.md",
        "2 R. N... 100644 100644 100644 ccc ddd R100 renamed file.txt",
        "f.txt",
        "? new.txt",
    ])
    let status = GitStatus.parse(data)
    #expect(status.kind == .ready)
    #expect(status.branch == "worktree-login-page")
    #expect(status.changedCount == 2)
    #expect(status.newCount == 1)
    #expect(status.changedFiles.contains("PLAN.md"))
    #expect(status.changedFiles.contains("renamed file.txt"))
    #expect(status.changedFiles.contains("f.txt"))
    #expect(status.changedFiles.contains("new.txt"))
    #expect(status.renamedFrom["renamed file.txt"] == "f.txt")
    #expect(status.isClean == false)
}

@Test func readsNamesWithSpacesAndLineBreaks() {
    let data = nul([
        "# branch.oid abcdef1234567890",
        "# branch.head main",
        "1 .M N... 100644 100644 100644 aaa bbb file with spaces.txt",
        "? weird\nname.txt",
    ])
    let status = GitStatus.parse(data)
    #expect(status.kind == .ready)
    #expect(status.changedFiles.contains("file with spaces.txt"))
    #expect(status.changedFiles.contains("weird\nname.txt"))
}

@Test func noBranch() {
    let status = GitStatus.parse(nul([
        "# branch.oid abcdef1234567890",
        "# branch.head (detached)",
    ]))
    #expect(status.kind == .noBranch)
    #expect(status.branch == nil)
    #expect(status.commit == "abcdef1234567890")
    #expect(status.isClean)
}

@Test func noCommitYet() {
    let status = GitStatus.parse(nul([
        "# branch.oid (initial)",
        "# branch.head master",
    ]))
    #expect(status.kind == .noCommits)
    #expect(status.branch == "master")
    #expect(status.commit == nil)
}

@Test func conflictedFiles() {
    let status = GitStatus.parse(nul([
        "# branch.oid abcdef1234567890",
        "# branch.head main",
        "u UU N... 100644 100644 100644 100644 aaa bbb ccc renamed file.txt",
    ]))
    #expect(status.conflictedFiles == ["renamed file.txt"])
    #expect(status.isClean == false)
}

@Test func brokenOutputIsUnknownNotClean() {
    #expect(GitStatus.parse(Data()).kind == .unknown)
    #expect(GitStatus.parse(Data()).isClean == false)
    #expect(GitStatus.parse(Data("not a status".utf8)).kind == .unknown)
    #expect(GitStatus.parse(nul(["# branch.oid abc"])).kind == .unknown)
    #expect(GitStatus.parse(nul([
        "# branch.oid abcdef1234567890",
        "# branch.head main",
        "1 broken",
    ])).isClean == false)
}

@Test func cleanStatusIsClean() {
    let status = GitStatus.parse(nul([
        "# branch.oid abcdef1234567890",
        "# branch.head main",
        "# branch.upstream origin/main",
        "# branch.ab +0 -0",
    ]))
    #expect(status.kind == .ready)
    #expect(status.isClean)
}

private func nul(_ records: [String]) -> Data {
    var data = Data()
    for record in records {
        data.append(contentsOf: record.utf8)
        data.append(0)
    }
    return data
}
