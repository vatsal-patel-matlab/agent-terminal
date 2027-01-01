import AgentCore
import AppKit

/// Panes that show web pages, for the user and for Claude.
extension WorkspaceController {
    private static let browserTitle = "Browser"

    /// The terminal that Git and new tabs follow: the one in front, or the one a browser was opened from.
    var shellPane: PaneID {
        browsers[model.focusedPane]?.origin ?? model.focusedPane
    }

    func hasContent(_ pane: PaneID) -> Bool {
        sessions[pane] != nil || browsers[pane] != nil
    }

    func focusPaneContent() {
        sessions[model.focusedPane]?.focus()
        browsers[model.focusedPane]?.focus()
    }

    /// The user's own browser. It keeps logins, and Claude cannot use it.
    func newBrowser() {
        guard !dashboardVisible else { return }
        let pane = PaneID()
        addBrowser(pane, origin: shellPane, isForClaude: false)
        model.splitFocused(axis: .vertical, newPane: pane)
        model.rename(pane, to: Self.browserTitle)
        refreshAfterUserFocus()
    }

    func closeBrowser(_ pane: PaneID) {
        guard let browser = browsers.removeValue(forKey: pane) else { return }
        browser.close()
        Log.browser.info("browser closed pane=\(pane, privacy: .public)")
    }

    /// Tells Claude that it has a browser. Without the program inside the app there is nothing to tell.
    func introduceBrowser(to event: HookEvent, reply: HookReply) {
        guard case .sessionStart = event.kind, event.isMainAgent,
              let program = Bundle.main.url(forResource: "agent-terminal", withExtension: nil)
        else { return }
        reply.send(Data(BrowserCommand.introduction(program: program.path).utf8))
    }

    /// A command from a terminal. It can reach only the browser that this terminal opened.
    func handleBrowserRequest(paneIDText: String, body: Data, reply: HookReply) {
        reply.hold()
        guard let owner = PaneID(uuidString: paneIDText), sessions[owner] != nil else {
            reply.send(BrowserCommand.reply(.failure(.init("This terminal is closed."))))
            return
        }
        switch BrowserCommand.parse(body) {
        case .failure(let problem):
            reply.send(BrowserCommand.reply(.failure(problem)))
        case .success(let command):
            Task { reply.send(BrowserCommand.reply(await runBrowser(command, for: owner))) }
        }
    }

    private func runBrowser(_ command: BrowserCommand, for owner: PaneID) async -> Result<String, BrowserCommand.Problem> {
        if command == .help { return .success(BrowserCommand.usage) }
        var browser = browsers.values.first { $0.isForClaude && $0.origin == owner }
        if browser == nil, case .open = command { browser = openClaudeBrowser(for: owner) }
        guard let browser else { return .failure(.init("No browser is open. Use open URL first.")) }
        if command == .close {
            keepingKeyboard { removePane(browser.paneID) }
            return .success("Closed.")
        }
        return await browser.run(command)
    }

    /// Opens beside Claude without taking the keyboard.
    private func openClaudeBrowser(for owner: PaneID) -> BrowserPane? {
        let pane = PaneID()
        guard model.addBeside(owner, newPane: pane) else { return nil }
        let browser = addBrowser(pane, origin: owner, isForClaude: true)
        model.rename(pane, to: Self.browserTitle)
        keepingKeyboard { refreshUI() }
        return browser
    }

    /// Arranging panes takes them out of the window for a moment, and then the keyboard moves.
    private func keepingKeyboard(_ change: () -> Void) {
        let keyboard = window?.firstResponder as? NSView
        change()
        if let keyboard, keyboard.window === window, window?.firstResponder !== keyboard {
            window?.makeFirstResponder(keyboard)
        }
    }

    @discardableResult
    private func addBrowser(_ pane: PaneID, origin: PaneID, isForClaude: Bool) -> BrowserPane {
        let browser = BrowserPane(paneID: pane, origin: origin, isForClaude: isForClaude)
        browser.onFocus = { [weak self] in
            guard let self, !dashboardVisible, model.focusedPane != pane else { return }
            focusPane(pane)
        }
        browser.onTitle = { [weak self] title in
            guard let self, !title.isEmpty, model.title(of: pane) != title else { return }
            model.rename(pane, to: title)
            refreshUI()
        }
        browsers[pane] = browser
        Log.browser.info("browser opened pane=\(pane, privacy: .public) claude=\(isForClaude, privacy: .public)")
        return browser
    }
}
