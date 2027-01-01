import AgentCore
import AppKit

/// Dashboard, stop, tasks and handoff. The views live in Dashboard/ and Tasks/.
extension WorkspaceController {
    func attachDashboard(requests: RequestController) {
        let dashboard = DashboardController(workspace: self, requests: requests)
        self.dashboard = dashboard
        if let content = window?.contentView {
            dashboard.attach(to: content, below: tabStrip)
        }
        dashboard.onHealthNote = { [weak self] pane, text in
            self?.onHealthNote?(pane, text)
        }
        refreshDashboard = { [weak dashboard, weak self] in
            dashboard?.setVisible(self?.dashboardVisible == true)
            dashboard?.reload()
        }
    }

    func rememberLastMessage(pane: PaneID, event: HookEvent) {
        guard case .stop = event.kind, let message = event.lastMessage else { return }
        lastMessages[pane] = message
        if handoffSource == pane { handoffSheet?.agentStopped(lastMessage: message) }
    }

    /// Every part of the workspace that follows Claude's events.
    func handleHook(pane: PaneID, event: HookEvent) {
        // Comes with every few lines of Claude's text, and only the phone shows that text.
        if case .messageDisplay = event.kind { return }
        queue.handle(pane: pane, event: event)
        gitHook(pane: pane, event: event)
        rememberLastMessage(pane: pane, event: event)
        handleDashboardHook(pane: pane, event: event)
    }

    func handleDashboardHook(pane: PaneID, event: HookEvent) {
        dashboard?.handle(pane: pane, event: event)
        tryStartWaitingTasks()
    }

    private static let returnKey: UInt16 = 36
    private static let deleteKey: UInt16 = 51
    private static let oKey: UInt16 = 31

    func handleDashboardKey(_ event: NSEvent) -> Bool {
        guard dashboardVisible, event.window === window else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command, let dashboard else { return false }
        // On the changes page, Command+Return belongs to the comment.
        if dashboard.model.shownPage == .changes, event.keyCode != Self.oKey { return false }
        // While you type in the terminal, these keys belong to Claude, not to a request.
        let isTyping = typingSession != nil
        switch event.keyCode {
        case Self.returnKey where !isTyping:
            dashboard.allow()
        case Self.deleteKey where !isTyping && !dashboard.model.denying:
            dashboard.beginDeny()
        case Self.oKey:
            dashboard.openSelectedTab()
        default:
            return false
        }
        return true
    }

    func takeNextStep() {
        guard dashboardVisible else { return }
        dashboard?.takeNextStep()
    }

    // MARK: Trying the work of an agent

    func tryCommand(for pane: PaneID) -> String {
        UserDefaults.standard.string(forKey: tryKey(pane)) ?? ""
    }

    /// The user wrote or saw this command a moment ago. Without one it is just a terminal.
    func tryWork(of pane: PaneID, command: String) -> PaneID {
        let command = command.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(command, forKey: tryKey(pane))
        return openTab(
            in: gitMonitor?.snapshot(for: pane)?.worktreePath ?? folder(of: pane),
            title: "\(model.title(of: pane)) try", command: command.isEmpty ? nil : command
        )
    }

    private func tryKey(_ pane: PaneID) -> String {
        "tryCommand.\(projectFolder(of: pane))"
    }

    func stopAllAgents(group: StopPlan.Group? = nil) {
        let tabs = model.tabs.map { pane in
            StopTab(
                pane: pane, name: model.title(of: pane),
                hasAgent: store.status(of: pane) != .noAgent,
                project: projectName(of: pane),
                goal: goal(of: pane),
                queuedPrompts: queue.queue(of: pane).items.map(\.text)
            )
        }
        let plan = StopPlan.make(tabs: tabs, group: group)
        guard let question = plan.question else { return }
        guard CloseConfirmation.confirmStopAll(message: question.message, detail: question.detail) else { return }
        plan.panesToClose.forEach(removePane)
    }

    func setGoal(_ goal: String, for pane: PaneID) {
        dashboard?.paneGoals[pane] = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        if var task = dashboard?.tasks.tasks.first(where: { $0.pane == pane }) {
            task.goal = goal
            dashboard?.tasks.update(task)
            dashboard?.saveTasks()
        }
        dashboard?.reload()
    }

    func goal(of pane: PaneID) -> String? {
        if let goal = dashboard?.tasks.tasks.first(where: { $0.pane == pane })?.goal, !goal.isEmpty {
            return goal
        }
        let stored = dashboard?.paneGoals[pane] ?? ""
        return stored.isEmpty ? nil : stored
    }

    func projectName(of pane: PaneID) -> String {
        projectName(ofFolder: projectFolder(of: pane))
    }

    private func projectFolder(of pane: PaneID) -> String {
        gitMonitor?.snapshot(for: pane)?.mainPath ?? folder(of: pane)
    }

    /// The folder's name. Two projects with the same name also show the folder they are in.
    func projectName(ofFolder path: String) -> String {
        let known = sessions.keys.map(projectFolder) + (dashboard?.tasks.tasks.map(\.projectFolder) ?? [])
        return ProjectName.shown(path, among: known)
    }
}
