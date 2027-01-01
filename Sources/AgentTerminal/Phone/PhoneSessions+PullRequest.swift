import AgentCore
import Foundation

/// What the phone sees of a session, and its pull request.
extension PhoneSessions {
    /// The newest steps of our Claude, the oldest of them first.
    func steps(of session: Session, limit: Int) -> [ActivityLog.Entry] {
        guard let pane = session.pane, isRunning(session), let activity = workspace.dashboard?.activity.activity(of: pane) else { return [] }
        let open = activity.open.values.sorted { $0.startedAt < $1.startedAt }
        return Array((activity.entries + open).suffix(limit))
    }

    func files(of session: Session) async -> [PhonePullRequest.File] {
        await pullRequests.openFiles(of: session) ?? []
    }

    func previewPullRequest(_ id: UUID) async -> Result<PhonePullRequest.Preview, PhoneProblem> {
        guard let session = session(id) else { return .failure(PhoneProblem(text: Self.notRunning)) }
        if let problem = notSendable(session) { return .failure(problem) }
        let result = await pullRequests.preview(of: session)
        previews[id] = try? result.get()
        return result
    }

    /// `stamp` names the preview that the user saw when pressing the button.
    func makePullRequest(_ id: UUID, stamp: String, title: String, text: String) async -> Result<String, PhoneProblem> {
        guard let session = session(id) else { return .failure(PhoneProblem(text: Self.notRunning)) }
        guard let shown = previews[id], shown.stamp == stamp else { return .failure(PhoneProblem(text: ChangeMaker.lookAgain)) }
        if let problem = notSendable(session) { return .failure(problem) }
        sending.insert(id)
        defer { sending.remove(id) }
        let result = await pullRequests.make(shown, title: title, text: text, for: session)
        if case .success(let address) = result {
            previews[id] = nil
            update(id) { $0.pullRequest = address }
        }
        return result
    }

    /// Files must not change while they are committed, and work of another program is not ours to send.
    private func notSendable(_ session: Session) -> PhoneProblem? {
        if sending.contains(session.id) { return PhoneProblem(text: "The pull request is being made. Wait until it is done.") }
        guard let pane = session.pane else { return nil }
        if isRunning(session) {
            return store.status(of: pane).isMidTurn ? PhoneProblem(text: "Claude is still working. Wait until it is done.") : nil
        }
        guard workspace.sessions[pane]?.hasRunningCommand() != true else {
            return PhoneProblem(text: "Something else runs in the tab of this session. Look at it on the Mac.")
        }
        return nil
    }
}
