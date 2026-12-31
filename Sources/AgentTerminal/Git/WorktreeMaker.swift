import AgentCore
import Foundation

/// Makes an empty worktree from the commit in the project folder. It never touches a changed file.
struct WorktreeMaker {
    enum Outcome: Equatable {
        case made(path: String)
        case failed(String)
    }

    let runner: GitRunner

    func make(name: String, main: String) async -> Outcome {
        guard WorktreeName.isAllowed(name), let head = await runner.head(in: main) else {
            return .failed("No copy was made. Git did not answer.")
        }
        // Otherwise the new folder would show up as a changed file of the project.
        guard await hidesWorktrees(main) else {
            return .failed("No copy was made. Its folder could not be hidden from Git status.")
        }
        let path = "\(main)/\(GitLimits.worktreeFolder)/\(name)"
        let added = await runner.run(
            ["worktree", "add", "-q", "-b", WorktreeName.branchName(for: name), path, head],
            in: main, reading: false, timeout: GitLimits.mergeTimeout
        )
        guard added.exitCode == 0 else { return .failed("No copy was made. " + added.message) }
        Log.git.info("worktree made for an open agent")
        return .made(path: path)
    }

    private func hidesWorktrees(_ main: String) async -> Bool {
        if await GitIgnoreCheck.isIgnored(in: main, runner: runner) { return true }
        guard let common = await runner.line(["rev-parse", "--path-format=absolute", "--git-common-dir"], in: main) else { return false }
        return GitIgnoreCheck.hideWorktrees(commonDir: common)
    }
}
