import AgentCore
import Foundation

/// Sends "continue" after the usage limit resets, to the agents for which the user asked it.
extension WorkspaceController {
    /// Nil unless the agent stopped at the usage limit.
    func limitState(of pane: PaneID) -> LimitContinue.State? {
        limitedAgent(pane).map { limitContinue.state(of: pane, agent: $0, now: Date()) }
    }

    var mayContinueAll: Bool {
        model.tabs.contains { limitState(of: $0)?.isOffered == true }
    }

    var waitingContinues: Int {
        model.tabs.filter { limitState(of: $0)?.isWaiting == true }.count
    }

    /// For a click of the user. False takes the plan back.
    func setContinue(_ continues: Bool, in panes: [PaneID]) {
        for pane in panes {
            guard let agent = limitedAgent(pane) else { continue }
            if continues { limitContinue.add(pane, agent: agent, now: Date()) } else { limitContinue.cancel(pane) }
            Log.queue.info("continue at reset pane=\(pane, privacy: .public) on=\(continues, privacy: .public)")
        }
        onLimitContinueChange()
        refreshUI()
        dashboard?.reload()
    }

    /// A clock calls this every few seconds. After sleep the time has simply passed.
    func continueAfterLimits() {
        if let pane = limitContinue.advance(now: Date(), agent: limitedAgent) { sendContinue(to: pane) }
        onLimitContinueChange()
        // What the bar offers depends on the time.
        for pane in model.tabs where store.status(of: pane) == .failed {
            paneLayout.chrome(of: pane)?.refreshGit()
        }
    }

    /// Claude can show a menu at the limit, and Return would choose something in it. Esc closes it without a choice.
    private func sendContinue(to pane: PaneID) {
        guard mayContinue(pane), let session = sessions[pane] else { return logNotContinued(pane) }
        PromptSender.pressEscape(in: session.terminalView)
        DispatchQueue.main.asyncAfter(deadline: .now() + PromptSender.escapeDelay) { [weak self] in
            guard let self else { return }
            // The user may have typed or closed the tab in the meantime.
            guard mayContinue(pane), let session = sessions[pane] else { return logNotContinued(pane) }
            PromptSender.send(LimitContinue.prompt, to: session.terminalView)
            Log.queue.info("continue sent pane=\(pane, privacy: .public)")
        }
    }

    /// Esc can make Claude report that it is ready again.
    private func mayContinue(_ pane: PaneID) -> Bool {
        let situation = promptSituation(of: pane)
        return PromptRule.continueProblem(in: situation) == nil || PromptRule.maySend(LimitContinue.prompt, in: situation)
    }

    private func logNotContinued(_ pane: PaneID) {
        Log.queue.error("continue not sent pane=\(pane, privacy: .public) reason=not ready")
    }

    private func limitedAgent(_ pane: PaneID) -> LimitedAgent? {
        guard store.status(of: pane) == .failed, let dashboard else { return nil }
        let now = Date()
        let situation = promptSituation(of: pane)
        let note = dashboard.health[pane]?.note(status: situation.status, now: now)
        return LimitStop(
            situation: situation, note: note, session: store.sessionID(of: pane), since: store.statusSince(of: pane)
        ).map { stop in
            // Without a known account it could be the limit of another one.
            let account = store.session(of: pane)?.claudeFolder.map(accountID)
            return LimitedAgent(
                stop: stop, limits: account.flatMap { usage.limits(at: now)[$0] }, situation: situation,
                hasRequest: dashboard.requests.oldest(in: pane) != nil
            )
        }
    }
}
