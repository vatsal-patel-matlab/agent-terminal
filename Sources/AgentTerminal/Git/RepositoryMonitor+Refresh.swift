import AgentCore
import Foundation

extension RepositoryMonitor {
    func locate(folder: String) async -> (worktree: String, repository: String)? {
        guard GitPaths.exists(folder) else { return nil }
        let result = await runner.run(
            ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir"], in: folder, reading: true
        )
        let lines = GitPaths.lines(result.stdout)
        guard result.exitCode == 0, lines.count == 2 else { return nil }
        return (lines[0], lines[1])
    }

    /// The first one listed is the main folder, and its commit is the target of all others.
    func worktreeSnapshots(_ listed: [WorktreeInfo], known: [String: GitStatus]) async -> [WorktreeSnapshot] {
        var rows: [WorktreeSnapshot] = []
        for info in listed {
            var row = WorktreeSnapshot(
                info: info, status: .unknown, commitsAhead: nil, conflict: nil, conflictFiles: [], changedFiles: []
            )
            if !info.isMissing, GitPaths.exists(info.path) {
                if let status = known[info.path] {
                    row.status = status
                } else {
                    row.status = await runner.status(in: info.path)
                }
                if let target = listed.first?.head, let commit = info.head {
                    let comparison = await comparison(target: target, commit: commit, in: info.path)
                    row.commitsAhead = comparison.ahead
                    row.conflict = comparison.test.conflict
                    row.conflictFiles = comparison.test.files
                    row.changedFiles = Set(comparison.files).union(row.status.changedFiles).sorted()
                }
            }
            rows.append(row)
        }
        return rows
    }

    /// Two agents in one folder.
    func sharedFolderWarning(for pane: PaneID) -> String? {
        let places = snapshots.values.map { snapshot in
            PaneGitPlace(
                pane: snapshot.pane, tabTitle: panes?.tabTitle(for: snapshot.pane) ?? "",
                worktreePath: snapshot.worktreePath, repositoryPath: snapshot.repositoryPath,
                agentRunning: isAgentRunning(snapshot.pane), changedFiles: []
            )
        }
        return OverlapRule.warnings(places: places).first { $0.pane == pane }?.text
    }

    /// Files that another worktree of the repository also changed, with or without a tab there.
    func sameFileWarnings(for worktree: String) -> [OverlapWarning] {
        guard let (repository, rows) = worktreesByRepo.first(where: { $0.value.contains { $0.info.path == worktree } })
        else { return [] }
        let places = rows.map { row in
            PaneGitPlace(
                pane: nil, tabTitle: "", worktreePath: row.info.path, repositoryPath: repository,
                agentRunning: false, changedFiles: row.changedFiles
            )
        }
        return OverlapRule.warnings(places: places).filter { $0.worktreePath == worktree }
    }
}
