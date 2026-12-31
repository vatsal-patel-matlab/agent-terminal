import AgentCore
import Foundation
import Testing

private func status(_ records: [String]) -> GitStatus {
    GitStatus.parse(Data((["# branch.oid abcdef1234567890", "# branch.head main"] + records).joined(separator: "\0").utf8))
}

@Test func stagedAndUnstagedAreApart() {
    var changes = status([
        "1 MM N... 100644 100644 100644 aaa bbb src/a b.ts",
        "1 D. N... 100644 000000 000000 aaa 000 old.ts",
        "2 R. N... 100644 100644 100644 ccc ddd R100 new name.ts", "was.ts",
        "u UU N... 100644 100644 100644 100644 a b c fight.ts",
        "? fresh.ts", "? inner/",
    ]).changes
    #expect(changes.staged.map(\.path) == ["src/a b.ts", "old.ts", "new name.ts"])
    #expect(changes.staged.map(\.change) == [.modified, .deleted, .renamed])
    #expect(changes.staged[0].stagedID == "bbb")
    #expect(changes.staged[2].allPaths == ["new name.ts", "was.ts"])
    #expect(changes.unstaged.map(\.path) == ["src/a b.ts", "fresh.ts"])
    #expect(changes.unstaged[1].change == .untracked)
    #expect(changes.conflicts.map(\.path) == ["fight.ts"])
    changes.count(staged: Data("3\t2\tsrc/a b.ts\u{0}1\t0\t\u{0}was.ts\u{0}new name.ts\u{0}-\t-\told.ts\u{0}broken".utf8), unstaged: Data())
    #expect(changes.staged[0].added == 3 && changes.staged[0].removed == 2)
    #expect(changes.staged[2].added == 1 && changes.staged[1].added == nil && changes.unstaged[0].added == nil)
}

@Test func syncFollowsTheCounts() {
    func step(_ records: [String], remotes: [String] = ["origin"]) -> SyncStep? {
        SyncStep.find(status: status(records), remotes: remotes)
    }
    let main = "# branch.upstream origin/main"
    #expect(step([main, "# branch.ab +2 -0"]) == .push(2, remote: "origin"))
    #expect(step([main, "# branch.ab +0 -3"]) == .pull(3, remote: "origin"))
    #expect(step([main, "# branch.ab +1 -3"]) == .diverged(ahead: 1, behind: 3, remote: "origin"))
    #expect(step([main, "# branch.ab +0 -0"]) == .upToDate(remote: "origin"))
    #expect(step([]) == .publish(remote: "origin"))
    #expect(step([main]) == .publish(remote: "origin"), "The branch on the remote was deleted")
    #expect(step([main, "# branch.ab +2 -0"], remotes: []) == nil)
    #expect(step(["# branch.upstream origin/develop", "# branch.ab +2 -0"]) == .publish(remote: "origin"),
            "Work that started from another branch never goes there")
    #expect(SyncStep.find(status: .unknown, remotes: ["origin"]) == nil)
}

@Test func commitButtonSaysWhatGoesIn() {
    let a = ChangedFile(path: "a", change: .modified), b = ChangedFile(path: "b", change: .untracked)
    func rule(_ changes: ChangeList, _ message: String = "x", branch: String? = "main") -> CommitRule {
        CommitRule.find(changes, message: message, branch: branch)
    }
    #expect(rule(ChangeList(staged: [a], unstaged: [b])) == CommitRule(title: "Commit 1 file", includesAll: false, problem: nil))
    #expect(rule(ChangeList(unstaged: [a, b])) == CommitRule(title: "Commit all 2 files", includesAll: true, problem: nil))
    #expect(rule(ChangeList(unstaged: [a]), " \n").problem != nil)
    #expect(rule(ChangeList()).problem != nil)
    #expect(rule(ChangeList(conflicts: [a], staged: [b])).problem != nil)
    #expect(rule(ChangeList(staged: [a]), branch: nil).problem != nil)
}

@Test func onlyAPlainPushIsAllowed() {
    #expect(!GitSafety.isForbidden(GitSafety.pushArguments(branch: "feature/x", remote: "origin")))
    for arguments in [
        ["push"], ["push", "origin", "main"], ["push", "-u", "origin", "refs/heads/a:refs/heads/main"],
        ["push", "-u", "origin", "+refs/heads/a:refs/heads/a"], ["push", "-u", "origin", ":refs/heads/a"],
        ["push", "-u", "--mirror", "refs/heads/a:refs/heads/a"], ["push", "-f", "origin", "refs/heads/a:refs/heads/a"],
        ["push", "-u", "origin", "refs/heads/:refs/heads/"], ["push", "--force", "-u", "origin", "refs/heads/a:refs/heads/a"],
    ] { #expect(GitSafety.isForbidden(arguments), "\(arguments)") }
    #expect(GitSafety.isForbidden(["reset", "--hard"]) && GitSafety.isForbidden(["checkout", "main"]))
}

@Test func logKeepsOddSubjectsAndSkipsBrokenLines() {
    let data = Data("aaaaaaaaaa\u{1f}bbb ccc\u{1f}Ann\u{1f}100\u{1f}Merge\u{1f}x\u{0}broken\u{0}ddd\u{1f}eee\u{1f}Bo\u{1f}50\u{1f}\u{0}".utf8)
    let log = CommitLog.parse(data, local: ["ddd"])
    #expect(log.map(\.id) == ["aaaaaaaaaa", "ddd"])
    #expect(log[0].subject == "Merge\u{1f}x" && log[0].shortID == "aaaaaaa")
    #expect(!log[0].canUndo(isNewest: true) && log[1].canUndo(isNewest: true) && !log[1].canUndo(isNewest: false))
}

@Test func changedPartOfALineIsFound() {
    let span = ChangedSpan.find(old: "let sum = 0;", new: "let cents = 0;")
    #expect(span?.old == 4 ..< 7 && span?.new == 4 ..< 9)
    #expect(ChangedSpan.find(old: "abc", new: "abcd")?.old.isEmpty == true)
    #expect(ChangedSpan.find(old: "return a", new: "import zzz") == nil)
    #expect(ChangedSpan.find(old: "same", new: "same") == nil)
    #expect(ChangedSpan.find(old: "", new: "") == nil)
}

@Test func hunkThatIsGoneIsNotCut() {
    let gone = DiffHunk(header: "@@ -1 +1 @@", lines: [])
    #expect(HunkPatch.cut(gone, from: Data()) == nil)
    #expect(HunkPatch.cut(gone, from: Data("diff --git a/a b/a\n--- a/a\n+++ b/a\n@@ -1 +1 @@\n-x\n+y\n".utf8)) == nil)
}
