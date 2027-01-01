import AgentCore
import AppKit

/// What zen mode goes back to when it began on the Agents page.
struct ZenReturn {
    var focusedPane: PaneID
    var dashboardReturnPane: PaneID?
}

/// Focus mode shows one pane of a tab. Zen mode shows one agent in full screen and nothing else.
extension WorkspaceController {
    var isZenMode: Bool { zen.isOn }

    /// What is on screen of the tab in front. Hidden panes are not part of it, so their alerts come.
    var stage: PaneStage {
        PaneStage(tree: model.selectedGroup, isFocusMode: isFocusMode, isZenMode: isZenMode)
    }

    func toggleFocusMode() {
        // With nothing to hide it would look broken, and the next split would surprise.
        guard isFocusMode || !dashboardVisible && model.selectedGroup.paneCount > 1 else { return NSSound.beep() }
        isFocusMode.toggle()
        Log.app.info("focus mode on=\(self.isFocusMode, privacy: .public)")
        refreshAfterUserFocus()
        focusFront()
    }

    // MARK: Zen mode

    func toggleZenMode() {
        // Not while a sheet waits for an answer.
        guard let window, isZenMode || window.attachedSheet == nil else { return NSSound.beep() }
        let mustSwitch = zen.toggle(isFullScreen: window.styleMask.contains(.fullScreen))
        zenModeChanged()
        if mustSwitch { window.toggleFullScreen(nil) }
    }

    /// For everything that zen mode hides, so that opening it never looks like nothing happened.
    func leaveZenMode() {
        guard isZenMode else { return }
        zenReturn = nil
        toggleZenMode()
    }

    func connectZenMode(to window: NSWindow, content: NSView) {
        zenNotice.onPress = { [weak self] in self?.focusNextWaitingAgent() }
        zenNotice.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(zenNotice)
        NSLayoutConstraint.activate([
            zenNotice.topAnchor.constraint(equalTo: content.topAnchor, constant: ZenNoticeButton.margin),
            zenNotice.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -ZenNoticeButton.margin),
        ])
        let center = NotificationCenter.default
        for name in [NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification] {
            center.addObserver(self, selector: #selector(fullScreenWillChange), name: name, object: window)
        }
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            center.addObserver(self, selector: #selector(fullScreenDidChange), name: name, object: window)
        }
    }

    @objc private func fullScreenWillChange(_ notification: Notification) {
        let wasOn = isZenMode
        zen.willMove(toFullScreen: notification.name == NSWindow.willEnterFullScreenNotification)
        if wasOn != isZenMode { zenModeChanged() }
    }

    @objc private func fullScreenDidChange(_ notification: Notification) {
        guard zen.didMove(toFullScreen: notification.name == NSWindow.didEnterFullScreenNotification) else { return }
        // macOS ignores a switch from inside its own notification.
        DispatchQueue.main.async { [weak self] in self?.window?.toggleFullScreen(nil) }
    }

    func fullScreenFailed() {
        guard let window else { return }
        Log.app.error("full screen failed")
        let wasOn = isZenMode
        zen.moveFailed(isFullScreen: window.styleMask.contains(.fullScreen))
        if wasOn { zenModeChanged() }
    }

    /// Nothing is closed for zen mode. Every view asks `isZenMode`, so leaving it shows what was there before.
    private func zenModeChanged() {
        Log.app.info("zen mode on=\(self.isZenMode, privacy: .public)")
        if isZenMode { leaveAgentsPageForZen() } else { returnToAgentsPage() }
        layoutTabStrip()
        refreshAfterUserFocus()
        focusFront()
    }

    private func leaveAgentsPageForZen() {
        guard dashboardVisible else { return }
        zenReturn = ZenReturn(focusedPane: model.focusedPane, dashboardReturnPane: dashboardReturnPane)
        if let pane = dashboard?.selectedPane(), sessions[pane] != nil { model.focus(pane) }
        dashboardVisible = false
    }

    private func returnToAgentsPage() {
        guard let back = zenReturn else { return }
        zenReturn = nil
        model.focus(back.focusedPane)
        dashboardReturnPane = back.dashboardReturnPane
        dashboardVisible = true
    }

    /// The only place that hides the tab bar.
    func layoutTabStrip() {
        tabStrip.isHidden = isZenMode
        tabStripHeight?.constant = isZenMode ? Theme.paneGap : TabStripView.height
    }

    /// The agent in front asks in its own terminal.
    func refreshZenNotice() {
        let others = store.summaries.filter { $0.status.isWaitingOrAsking && $0.pane != model.focusedPane }
        zenNotice.show(isZenMode ? AgentOverview(others).counters.first : nil)
    }

    /// The keyboard goes to what is in front. A wide Changes panel can cover the terminal.
    private func focusFront() {
        guard !dashboardVisible else { return }
        if paneLayout.isHidden { showGitPanel(page: gitPanel.page) } else { focusedSession()?.focus() }
    }
}
