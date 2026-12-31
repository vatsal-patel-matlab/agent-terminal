import AgentCore
import AppKit

/// Starts and ends shells, and sends prompts to them.
extension WorkspaceController {
    func startSession(_ pane: PaneID, directory: String) {
        let session = TerminalPaneSession(paneID: pane, startDirectory: directory, socketPath: socketPath)
        session.delegate = self
        sessions[pane] = session
        store.add(pane: pane)
        session.startShell()
        gitMonitor?.paneOpened(pane)
        Log.app.info("pane opened pane=\(pane, privacy: .public)")
    }

    func endSession(_ pane: PaneID) {
        guard let session = sessions.removeValue(forKey: pane) else { return }
        onPaneClosed?(pane)
        gitMonitor?.paneClosed(pane)
        startCommands[pane]?.stop()
        startCommands[pane] = nil
        pendingTasks[pane] = nil
        store.remove(pane: pane)
        lastMessages[pane] = nil
        dashboard?.paneClosed(pane)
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

    func anyRunningCommand() -> Bool {
        sessions.values.contains { $0.hasRunningCommand() }
    }

    func terminateAll() {
        noteQuitting()
        testRunner.stop()
        Array(sessions.keys).forEach(endSession)
    }
}
