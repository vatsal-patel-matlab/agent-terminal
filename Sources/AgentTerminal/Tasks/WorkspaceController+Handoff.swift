import AgentCore
import Foundation

/// Gives the work of one agent to another.
extension WorkspaceController {
    func presentHandoff(from pane: PaneID? = nil) {
        guard let window else { return }
        let source = pane ?? model.focusedPane
        guard store.status(of: source) != .noAgent else { return }
        let project = gitMonitor?.snapshot(for: source)?.repositoryPath ?? folder(of: source)
        let snap = gitMonitor?.snapshot(for: source)
        let destinations = handoffDestinations(from: source, project: project)
        let uncommitted = snap.map { !$0.status.isClean } ?? false
        let sheet = HandoffSheet()
        handoffSheet = sheet
        handoffSource = source
        sheet.present(
            on: window, agentName: model.title(of: source), destinations: destinations,
            uncommitted: uncommitted,
            canAskSummary: store.status(of: source) == .ready || store.status(of: source) == .done,
            parts: handoffParts(from: source, summary: lastMessages[source] ?? ""),
            onHandOff: { [weak self] draft in self?.sendHandoff(draft, from: source) },
            onAskSummary: { [weak self] in
                self?.sendPrompt(HandoffText.summaryPrompt, to: source)
            },
            onAskCommit: { [weak self] in
                self?.askClaude("Commit your work", in: snap?.worktreePath ?? "")
            },
            onCancel: {}
        )
    }

    func handoffParts(from pane: PaneID, summary: String) -> HandoffParts {
        let task = dashboard?.tasks.tasks.first { $0.pane == pane }
        let snap = gitMonitor?.snapshot(for: pane)
        return HandoffParts(
            taskText: task?.text ?? "",
            summary: summary,
            changedFiles: changedFiles(of: pane),
            branch: snap?.status.branch ?? "",
            commit: snap?.status.commit ?? ""
        )
    }

    func changedFiles(of pane: PaneID) -> [String] {
        let project = gitMonitor?.snapshot(for: pane)?.repositoryPath ?? ""
        return gitMonitor?.worktreesByRepo[project]?.first {
            $0.info.path == gitMonitor?.snapshot(for: pane)?.worktreePath
        }?.changedFiles ?? gitMonitor?.snapshot(for: pane)?.status.changedFiles ?? []
    }

    func handoffDestinations(from pane: PaneID, project: String) -> [HandoffDestination] {
        var items = [HandoffDestination(id: "new", title: "A new agent, starting from this branch")]
        let candidates = sessions.keys.compactMap { other -> HandoffCandidate? in
            guard other != pane, store.status(of: other) != .noAgent else { return nil }
            let folder = gitMonitor?.snapshot(for: other)?.repositoryPath ?? folder(of: other)
            return HandoffCandidate(pane: other, projectFolder: folder)
        }
        for candidate in HandoffText.offered(candidates, sourceProject: project) {
            let status = store.status(of: candidate.pane).displayText ?? ""
            items.append(HandoffDestination(
                id: candidate.pane.rawValue.uuidString,
                title: "\(model.title(of: candidate.pane)) (\(status), goes to its queue)"
            ))
        }
        return items
    }

    func sendHandoff(_ draft: HandoffDraft, from pane: PaneID) {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            showGitNotice(HandoffText.empty)
            return
        }
        if text.count > QueueText.promptLimit {
            showGitNotice(HandoffText.tooLong)
            return
        }
        if draft.destinationID == "new" {
            let snap = gitMonitor?.snapshot(for: pane)
            let project = snap?.mainPath ?? folder(of: pane)
            let name = WorktreeName.unused(
                WorktreeName.fromTask("handoff \(model.title(of: pane))"),
                taken: worktreeFolders(in: project).union(dashboard?.tasks.tasks.map(\.name) ?? [])
            )
            let started = AgentTask(
                text: text, projectFolder: project, name: name, goal: goal(of: pane) ?? "", start: .now, state: .waiting,
                claudeFolder: accounts.chosen.folder
            )
            startFolders[started.id] = snap?.worktreePath
            dashboard?.tasks.add(started)
            dashboard?.saveTasks()
            startWaitingTask(started.id, user: true)
            offerStop(pane)
            return
        }
        guard let id = UUID(uuidString: draft.destinationID) else { return }
        if deliver(text, to: PaneID(rawValue: id)) { offerStop(pane) }
    }

    /// The first agent goes on until the user stops it.
    func offerStop(_ pane: PaneID) {
        Task {
            let name = model.title(of: pane)
            guard await askGit("Handed off \(name).", detail: "It is still open.", button: "Stop \(name)…", cancel: "Keep it"),
                  sessions[pane] != nil
            else { return }
            stopAgent(pane)
        }
    }
}
