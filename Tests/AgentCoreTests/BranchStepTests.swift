import AgentCore
import Testing

private func step(
    _ state: WorktreeState, changed: Int = 0, commits: Int = 0, files: [String] = [],
    hasAgent: Bool = true, canRemove: Bool = false
) -> BranchStep {
    BranchStep.next(
        state: state, changed: changed, commits: commits, conflictFiles: files, way: BranchWay(branch: "one", goal: .merge(into: "trunk")),
        hasAgent: hasAgent, canRemove: canRemove
    )
}

@Test func everyStateHasItsNextStep() {
    #expect(step(.notCommitted, changed: 2).action == .commit)
    #expect(step(.notCommitted, changed: 2).progress == .changed)
    #expect(step(.ready, commits: 1).action == .merge)
    #expect(step(.ready, commits: 1).progress == .committed)
    #expect(step(.conflict, commits: 1, files: ["a.txt"]).action == .mergeIn(branch: "trunk"))
    #expect(step(.conflict, commits: 1, files: ["a.txt", "b.txt"]).text.contains("2 files"))
    #expect(step(.nothingToMerge, canRemove: true).action == .remove)
    #expect(step(.nothingToMerge, canRemove: false).action == nil)
    #expect(step(.unknown).progress == nil)
}

@Test func onlyANothingLeftBranchCanBeMerged() {
    func progress(_ state: WorktreeState) -> BranchStep.Progress? {
        BranchStep.next(
            state: state, changed: 0, commits: 1, conflictFiles: [], way: BranchWay(branch: "one", goal: .merge(into: "trunk")),
            hasAgent: true, canRemove: false, isMerged: true
        ).progress
    }
    #expect(progress(.nothingToMerge) == .merged)
    // New commits after the merge count again.
    #expect(progress(.ready) == .committed)
}

@Test func aBusyAgentIsNotInterrupted() {
    #expect(step(.working, changed: 2, commits: 1).action == nil)
    #expect(step(.needsYou, changed: 2, commits: 1).action == nil)
}

@Test func onlyARunningClaudeCanBeAsked() {
    #expect(step(.notCommitted, changed: 1, hasAgent: false).action == .startClaude)
    #expect(step(.conflict, commits: 1, hasAgent: false).action == .startClaude)
    // Merging needs no agent.
    #expect(step(.ready, commits: 1, hasAgent: false).action == .merge)
}

@Test func onlyQuestionsToClaudeArePrompts() {
    #expect(BranchAction.commit.prompt != nil)
    #expect(BranchAction.mergeIn(branch: "trunk").prompt?.contains("trunk") == true)
    for action: BranchAction in [.merge, .startClaude, .remove] { #expect(action.prompt == nil) }
}
