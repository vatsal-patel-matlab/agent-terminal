import AgentCore
import Testing

@Test func suggestedNameIsAlwaysFree() {
    let branches: Set<String> = [WorktreeName.branchName(for: "task"), "main"]
    #expect(WorktreeName.free(forTask: "", existingFolders: [], existingBranches: branches) == "task-2")
    #expect(WorktreeName.free(forTask: "Task", existingFolders: ["task-2"], existingBranches: branches) == "task-3")
    #expect(WorktreeName.free(forTask: "main", existingFolders: [], existingBranches: branches) == "main")
}
