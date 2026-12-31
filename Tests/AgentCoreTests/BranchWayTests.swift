import AgentCore
import Testing

private let remote = RemoteBranches(
    remote: "origin", commits: ["develop": "1", "main": "2", "staging": "3", "feature/cart": "4"], defaultBranch: "main"
)

private func way(_ branch: String?, isMain: Bool = false, main: String?, _ remote: RemoteBranches? = remote, chosen: String? = nil) -> BranchWay {
    BranchWay.find(branch: branch, isMain: isMain, mainBranch: main, remote: remote, chosen: chosen)
}

@Test func remoteBranchesAreRead() {
    let lines = ["origin/HEAD\0a\0origin/main", "origin/main\0a\0", "origin/feature/x\0b\0", "fork/main\0c\0"]
    let read = RemoteBranches.parse(lines)
    #expect(read == RemoteBranches(remote: "origin", commits: ["main": "a", "feature/x": "b"], defaultBranch: "main"))
    #expect(RemoteBranches.parse(["fork/dev\0c\0"])?.remote == "fork")
    for broken in [[], [""], ["origin"], ["origin/HEAD\0a\0"], ["origin/x"]] { #expect(RemoteBranches.parse(broken) == nil) }
}

@Test func teamBranchesAreShared() {
    for name in ["main", "Develop", "staging", "production", "release/1.2"] { #expect(remote.isShared(name)) }
    for name in ["feature/cart", "worktree-main", "develop-login"] { #expect(!remote.isShared(name)) }
    #expect(RemoteBranches(remote: "o", commits: ["core": "1"], defaultBranch: "core").isShared("core"))
    #expect(remote.targets == ["develop", "main", "staging", "feature/cart"])
}

@Test func nothingIsMergedIntoASharedBranch() {
    #expect(way("worktree-a", main: "develop").goal == .pullRequest(into: "develop"))
    #expect(way("worktree-a", main: "staging").goal == .pullRequest(into: "staging"))
    // What is open in the project folder changes with every other task.
    #expect(way("worktree-a", main: "feature/cart").goal == .pullRequest(into: "develop"))
    #expect(way("worktree-a", main: "develop", chosen: "feature/cart").goal == .pullRequest(into: "feature/cart"))
    // Without a remote there are no pull requests.
    #expect(way("worktree-a", main: "main", nil) == BranchWay(branch: "worktree-a", goal: .merge(into: "main")))
    #expect(way("main", isMain: true, main: "main", nil).goal == nil)
}

@Test func workInTheProjectFolder() {
    #expect(way("develop", isMain: true, main: "develop") == BranchWay(branch: "develop", isShared: true, goal: .pullRequest(into: "develop")))
    #expect(way("feature/cart", isMain: true, main: "feature/cart").goal == .pullRequest(into: "develop"))
    #expect(way("feature/cart", isMain: true, main: "feature/cart", chosen: "staging").goal == .pullRequest(into: "staging"))
    #expect(way("feature/cart", isMain: true, main: "feature/cart", chosen: "gone").goal == .pullRequest(into: "develop"))
    #expect(way("a", isMain: true, main: "a", RemoteBranches(remote: "o", commits: ["a": "1"])).goal == nil)
}

@Test func theStepNamesTheRealBranches() {
    func step(_ state: WorktreeState, _ way: BranchWay, changed: Int = 0, commits: Int = 0) -> BranchStep {
        BranchStep.next(
            state: state, changed: changed, commits: commits, conflictFiles: [], way: way,
            conflictBranch: "origin/develop", hasAgent: true, canRemove: false
        )
    }
    let shared = way("develop", isMain: true, main: "develop"), own = way("login", main: "develop")
    #expect(step(.notCommitted, shared, changed: 1).action == .commitToNewBranch)
    #expect(step(.notCommitted, shared, changed: 1).stations.map(\.isDone) == [true, false, false])
    #expect(step(.notCommitted, own, changed: 1).action == .commit)
    #expect(step(.notCommitted, own, changed: 1).stations[1].title.contains("login"))
    #expect(step(.ready, own, commits: 2).action == .pullRequest)
    #expect(step(.ready, own, commits: 2).stations.last?.title.contains("develop") == true)
    #expect(step(.ready, own, commits: 2).stations.map(\.isDone) == [true, true, false])
    #expect(step(.conflict, own, commits: 2).action == .mergeIn(branch: "origin/develop"))
    // Commits that are already on a shared branch have no button.
    #expect(step(.ready, shared, commits: 1).action == nil)
}

@Test func plansSayWhatHappens() {
    let request = BranchPlan.pullRequest(branch: "login", commits: 2)
    #expect(request.steps("develop").count == 2)
    #expect(request.prompt("develop")?.contains("develop") == true && request.prompt("develop")?.contains("login") == true)
    let copy = BranchPlan.separateCopy(branch: "develop", main: "/p")
    #expect(copy.prompt("a")?.contains("EnterWorktree tool with the path /p/.claude/worktrees/a") == true)
    let commit = BranchPlan.newBranch(from: "develop", files: 1)
    #expect(commit.prompt("feature/login")?.contains("feature/login") == true)
    for bad in ["", " ", "a b", "-x", "a..b", "a;rm -rf x", "$(x)", "a/", "a.lock", "x\ny"] {
        #expect(!BranchPlan.isBranchName(bad) && commit.prompt(bad) == nil)
    }
}
