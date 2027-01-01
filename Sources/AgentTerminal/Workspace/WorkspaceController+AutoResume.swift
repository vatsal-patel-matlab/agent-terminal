import AgentCore
import Foundation

/// Resumes the Claude chats of restored tabs by itself, when the user chose that in Settings.
extension WorkspaceController {
    private static let autoResumeGap: TimeInterval = 1

    /// One after another, so that many agents do not start at the same moment.
    func resumeByItself(_ panes: [PaneID]) {
        let offered = panes.filter(offersResume)
        autoResumes.formUnion(offered)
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
    private func resumeWhenReady(_ pane: PaneID, deadline: Date, byUser: Bool = false) async -> Bool {
        var isWanted: Bool { autoResumes.contains(pane) && offersResume(pane) }
        var isReady: Bool { sessions[pane]?.bracketedPasteMode == true }
        while isWanted, !isReady, Date() < deadline {
            try? await Task.sleep(for: .seconds(GitLimits.startCommandPoll))
        }
        let mayResume = isWanted
        autoResumes.remove(pane)
        guard mayResume, isReady else {
            if byUser, mayResume { showGitNotice(StartCommand.notReadyMessage) }
            logNotResumed(pane, reason: mayResume ? "shell not ready" : "used, dismissed or closed")
            return false
        }
        return resumeClaude(in: pane, byUser: byUser)
    }

    /// For a chat that the user chose. Goes to its tab when it has one.
    func openChat(_ chat: ClaudeChatMatch) {
        if let pane = sessions.keys.first(where: { store.session(of: $0)?.id == chat.session }) { return openPane(pane) }
        let session = SavedSession(id: chat.session, claudeFolder: chat.accountFolder)
        let waiting = sessions.keys.first { resumeOffers[$0]?.id == chat.session }
        if let waiting { openPane(waiting) }
        guard let pane = waiting ?? openSavedTab(SavedPane(folder: chat.folder, session: session)) else { return }
        autoResumes.insert(pane)
        let deadline = Date().addingTimeInterval(GitLimits.startCommandTimeout)
        Task { _ = await resumeWhenReady(pane, deadline: deadline, byUser: true) }
    }

    func logNotResumed(_ pane: PaneID, reason: String) {
        Log.layouts.info("pane=\(pane, privacy: .public) not resumed by itself reason=\(reason, privacy: .public)")
    }
}
