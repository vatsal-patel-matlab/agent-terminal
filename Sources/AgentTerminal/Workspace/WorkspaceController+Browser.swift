import AgentCore
import AppKit

/// The one browser. The user and all agents share it, beside the terminals or on the Agents page.
extension WorkspaceController {
    func connectBrowser() {
        browserSettings.onChange = { [weak self] in self?.applyBrowserSettings() }
        applyBrowserSettings()
    }

    /// For the button, the shortcut and the menu. When it is off, the switch for it is shown.
    func toggleBrowser() {
        guard browserSettings.isOn else { return showSettings() }
        toggleGitPanel(page: .browser)
    }

    func applyBrowserSettings() {
        let isOn = browserSettings.isOn
        if !isOn { removeBrowser() }
        browser?.view.showsClaude = browserSettings.claudeMayUse
        tabStrip.showsBrowser = isOn
        gitPanel.showsBrowser = isOn
        refreshDashboard()
    }

    /// Puts the page where the user looks now.
    func placeBrowser() {
        guard browserSettings.isOn else { return }
        if dashboardVisible {
            guard let dashboard, dashboard.model.shownPage == .browser else { return }
            dashboard.browserBox.take(openedBrowser().view)
        } else if gitPanelVisible, gitPanel.page == .browser {
            gitPanel.browserBox.take(openedBrowser().view)
        }
    }

    func leaveBrowser() {
        if dashboardVisible { dashboard?.leaveChanges() } else { hideGitPanel() }
    }

    /// Made only when it is needed, because a page uses memory.
    private func openedBrowser() -> BrowserPage {
        if let browser { return browser }
        let page = BrowserPage()
        page.view.showsClaude = browserSettings.claudeMayUse
        page.view.onClose = { [weak self] in self?.leaveBrowser() }
        browser = page
        Log.browser.info("browser opened")
        return page
    }

    private func removeBrowser() {
        if dashboard?.model.page == .browser { dashboard?.model.page = .conversation }
        if gitPanel.page == .browser {
            gitPanel.show(page: .review)
            if gitPanelVisible { hideGitPanel() }
        }
        guard let browser else { return }
        browser.close()
        self.browser = nil
        Log.browser.info("browser closed")
    }

    // MARK: Claude

    /// Tells Claude that it has a browser, if the user allowed that.
    func introduceBrowser(to event: HookEvent, reply: HookReply) {
        guard browserSettings.claudeMayUse, case .sessionStart = event.kind, event.isMainAgent,
              let program = Bundle.main.url(forResource: "agent-terminal", withExtension: nil)
        else { return }
        reply.send(Data(BrowserCommand.introduction(program: program.path).utf8))
    }

    func handleBrowserRequest(paneIDText: String, body: Data, reply: HookReply) {
        reply.hold()
        guard let pane = PaneID(uuidString: paneIDText), sessions[pane] != nil else {
            return reply.send(BrowserCommand.reply(.failure(.init("This terminal is closed."))))
        }
        guard browserSettings.claudeMayUse else {
            return reply.send(BrowserCommand.reply(.failure(.init(
                "The browser is off for Claude. Only the user can turn it on, in Agent Terminal > Settings."
            ))))
        }
        switch BrowserCommand.parse(body) {
        case .failure(let problem):
            reply.send(BrowserCommand.reply(.failure(problem)))
        case .success(let command):
            Task { reply.send(BrowserCommand.reply(await runBrowser(command, for: pane))) }
        }
    }

    private func runBrowser(_ command: BrowserCommand, for pane: PaneID) async -> Result<String, BrowserCommand.Problem> {
        if command == .help { return .success(BrowserCommand.usage) }
        guard browserTurn.take(by: pane, at: Date()) else {
            return .failure(.init("Another agent uses the browser now. Try again in a minute."))
        }
        if case .open = command { showBrowserForClaude() }
        guard let browser else { return .failure(.init("No page is open. Use open URL first.")) }
        let result = await browser.run(command)
        // A long wait also counts as use.
        if sessions[pane] != nil { _ = browserTurn.take(by: pane, at: Date()) }
        return result
    }

    /// The keyboard stays where it is, and a panel or page that the user opened stays too.
    private func showBrowserForClaude() {
        _ = openedBrowser()
        guard !dashboardVisible, !gitPanelVisible else { return }
        gitPanelVisible = true
        gitPanel.show(page: .browser)
        layoutGitPanel()
    }
}
