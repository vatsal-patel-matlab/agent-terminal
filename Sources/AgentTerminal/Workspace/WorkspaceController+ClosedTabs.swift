import AgentCore
import Foundation

/// A tab that the user closed.
struct ClosedTab {
    static let limit = 10

    var saved: SavedPane
    /// Where its agent worked. This can be a worktree, while the shell stayed in the project folder.
    var workFolder: String
}

/// Reopen Closed Tab. Kept in memory only.
extension WorkspaceController {
    var mayReopenClosedTab: Bool { !closedTabs.isEmpty }

    /// Every way in which the user closes a tab in the app. Quitting and the clean-up after a merge do not count.
    func closeByUser(_ pane: PaneID) {
        if sessions[pane] != nil {
            let saved = savedPane(of: pane)
            let workFolder = gitMonitor?.snapshot(for: pane)?.worktreePath ?? saved.folder
            closedTabs = (closedTabs + [ClosedTab(saved: saved, workFolder: workFolder)]).suffix(ClosedTab.limit)
        }
        removePane(pane)
    }

    func reopenClosedTab() {
        guard let closed = closedTabs.popLast(), let (group, panes) = SavedPaneTree.pane(closed.saved).opened() else { return }
        dashboardVisible = false
        _ = startSessions(panes)
        model.addGroup(group)
        // The conversation was about files that are gone when the worktree was removed.
        let offer = GitPaths.isFolder(closed.workFolder) ? closed.saved.session : nil
        for pane in panes {
            model.rename(pane.id, to: closed.saved.title ?? "")
            resumeOffers[pane.id] = offer
        }
        refreshAfterUserFocus()
        Log.layouts.info("closed tab reopened offersResume=\(offer != nil, privacy: .public)")
    }
}
