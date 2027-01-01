import AgentCore
import AppKit

/// Starts and ends shells, and sends prompts to them.
extension WorkspaceController {
    func startSession(_ pane: PaneID, directory: String) {
        let session = TerminalPaneSession(paneID: pane, startDirectory: directory, socketPath: socketPath)
        session.delegate = self
        session.view.showsMiniMap = settings.settings.showsMiniMap
        sessions[pane] = session
        applyLook(to: session)
        store.add(pane: pane)
        session.startShell()
        gitMonitor?.paneOpened(pane)
        Log.app.info("pane opened pane=\(pane, privacy: .public)")
    }

    func endSession(_ pane: PaneID) {
        guard let session = sessions.removeValue(forKey: pane) else { return }
        onPaneClosed?(pane)
        // This order keeps the choice on the Agents page: its task stops, then the agent goes, then its folder.
        dashboard?.paneClosed(pane)
        store.remove(pane: pane)
        startingAgents[pane] = nil
        resumeOffers[pane] = nil
        gitMonitor?.paneClosed(pane)
        startCommands[pane]?.stop()
        startCommands[pane] = nil
        pendingTasks[pane] = nil
        browserTurn.end(for: pane)
        appearance.resetTextSize(of: pane)
        lastMessages[pane] = nil
        usage.remove(pane: pane)
        session.terminateShell()
        Log.app.info("pane closed pane=\(pane, privacy: .public)")
    }

    func promptSituation(of pane: PaneID) -> PromptRule.Situation {
        let session = sessions[pane]
        return PromptRule.Situation(
            paneOpen: session != nil,
            status: store.status(of: pane),
            hasRunningCommand: session?.hasRunningCommand() ?? false,
            bracketedPaste: session?.bracketedPasteMode ?? false,
            hasUnsentText: store.hasUnsentText(in: pane)
        )
    }

    /// Used by the queue. It never shows a window and never sends twice.
    func trySendPrompt(_ text: String, to pane: PaneID) -> Bool {
        let situation = promptSituation(of: pane)
        guard PromptRule.maySend(text, in: situation), let session = sessions[pane] else { return false }
        PromptSender.send(PromptRule.cleaned(text), to: session.terminalView)
        return true
    }

    func sendPrompt(_ text: String, to pane: PaneID) {
        let situation = promptSituation(of: pane)
        if trySendPrompt(text, to: pane) {
            return
        }
        if sessions[pane] != nil {
            openPane(pane)
        } else {
            showMainWindow()
        }
        PromptProblem.show(reason: PromptRule.reason(text, in: situation) ?? PromptProblem.notReady, text: text)
    }

    func folder(of pane: PaneID) -> String {
        sessions[pane]?.currentWorkingDirectory() ?? ""
    }

    func showMainWindow() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func directoryForNewPane() -> String {
        focusedSession()?.currentWorkingDirectory() ?? homeDirectory
    }

    func focusedSession() -> TerminalPaneSession? {
        sessions[model.focusedPane]
    }

    /// The terminal that has the keyboard, in its tab or on the Agents page.
    var typingSession: TerminalPaneSession? {
        guard let view = window?.firstResponder else { return nil }
        return sessions.values.first { $0.terminalView === view }
    }

    func anyRunningCommand() -> Bool {
        sessions.values.contains { $0.hasRunningCommand() }
    }

    func terminateAll() {
        noteQuitting()
        // Before the tabs go, or nothing would be left to open again.
        tabMemory?.finish()
        testRunner.stop()
        Array(sessions.keys).forEach(endSession)
    }
}
