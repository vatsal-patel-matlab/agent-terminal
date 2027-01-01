import AgentCore
import Foundation

/// Resumes the Claude chats of restored tabs by itself, when the user chose that in Settings.
extension WorkspaceController {
    private static let autoResumeGap: TimeInterval = 1

    /// One after another, so that many agents do not start at the same moment.
    func resumeByItself(_ panes: [PaneID]) {
        let offered = panes.filter(offersResume)
        autoResumes = Set(offered)
        guard !offered.isEmpty else { return }
        Task { [weak self, accounts] in
            // The user's own command for an account is known only after the search.
            await accounts.refresh()
            let deadline = Date().addingTimeInterval(GitLimits.startCommandTimeout)
            for pane in offered where await self?.resumeWhenReady(pane, deadline: deadline) == true {
                try? await Task.sleep(for: .seconds(Self.autoResumeGap))
            }
        }
    }

    /// Typing in the pane takes it out of `autoResumes`, and dismissing its bar takes the offer away.
    private func resumeWhenReady(_ pane: PaneID, deadline: Date) async -> Bool {
        var isWanted: Bool { autoResumes.contains(pane) && offersResume(pane) }
        var isReady: Bool { sessions[pane]?.bracketedPasteMode == true }
        while isWanted, !isReady, Date() < deadline {
            try? await Task.sleep(for: .seconds(GitLimits.startCommandPoll))
        }
        let mayResume = isWanted
        autoResumes.remove(pane)
        guard mayResume, isReady else {
            logNotResumed(pane, reason: mayResume ? "shell not ready" : "used, dismissed or closed")
            return false
        }
        return resumeClaude(in: pane, byUser: false)
    }

    func logNotResumed(_ pane: PaneID, reason: String) {
        Log.layouts.info("pane=\(pane, privacy: .public) not resumed by itself reason=\(reason, privacy: .public)")
    }
}
