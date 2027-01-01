import AppKit
import AgentCore
import SwiftTerm

@MainActor
protocol TerminalPaneSessionDelegate: AnyObject {
    func terminalSessionDidExit(_ session: TerminalPaneSession)
    func terminalSessionWasClicked(_ session: TerminalPaneSession)
    func terminalSessionTitleDidChange(_ session: TerminalPaneSession, title: String)
    func terminalSessionDidPaste(_ session: TerminalPaneSession)
    func terminalSession(_ session: TerminalPaneSession, didClick paths: [PathInText], isLink: Bool)
}

@MainActor
final class TerminalPaneSession: NSObject, @preconcurrency LocalProcessTerminalViewDelegate {
    let paneID: PaneID
    let terminalView: AgentTerminalView
    /// What a tab or the Agents page shows.
    let view: TerminalBox
    weak var delegate: TerminalPaneSessionDelegate?
    private let socketPath: String?
    private(set) var startDirectory: String
    private(set) var failedToStart = false

    init(paneID: PaneID, startDirectory: String, socketPath: String?) {
        self.paneID = paneID
        self.socketPath = socketPath
        self.startDirectory = startDirectory
        terminalView = AgentTerminalView(frame: .zero)
        view = TerminalBox(terminalView: terminalView)
        super.init()
        terminalView.processDelegate = self
        terminalView.onMouseDown = { [weak self] in
            guard let self else { return }
            focus()
            delegate?.terminalSessionWasClicked(self)
        }
        terminalView.onPaste = { [weak self] in
            guard let self else { return }
            delegate?.terminalSessionDidPaste(self)
        }
        terminalView.onOpenFile = { [weak self] paths, isLink in
            guard let self else { return }
            delegate?.terminalSession(self, didClick: paths, isLink: isLink)
        }
    }

    var bracketedPasteMode: Bool {
        terminalView.getTerminal().bracketedPasteMode
    }

    func startShell() {
        failedToStart = false
        let shell = ProcessInspection.loginShellPath()
        let loginArg = ShellEnvironment.loginArgument(for: shell)
        terminalView.startProcess(
            executable: shell,
            environment: ShellEnvironment.variables(socketPath: socketPath, paneID: paneID),
            execName: loginArg,
            currentDirectory: startDirectory
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            if !self.terminalView.process.running, self.terminalView.process.shellPid == 0 {
                self.failedToStart = true
                self.terminalView.feed(text: "\r\nCould not start shell (\(shell)).\r\n")
                Log.terminal.error("pane=\(self.paneID, privacy: .public) shell failed to start")
            }
        }
    }

    func currentWorkingDirectory() -> String {
        let pid = terminalView.process.shellPid
        if let cwd = ProcessInspection.workingDirectory(of: pid) {
            return cwd
        }
        return startDirectory
    }

    func hasRunningCommand() -> Bool {
        ProcessInspection.hasRunningCommand(shellPID: terminalView.process.shellPid)
    }

    /// The shell itself would get what is typed now, and not a program that it started.
    var isShellInFront: Bool {
        let process = terminalView.process
        return process?.running == true && tcgetpgrp(process?.childfd ?? -1) == process?.shellPid
    }

    func terminateShell() {
        guard terminalView.process.running else { return }
        let pid = terminalView.process.shellPid
        terminalView.terminate()
        guard pid > 0 else { return }
        // Interactive shells ignore SwiftTerm's SIGTERM. SIGHUP means "the terminal closed".
        kill(pid, SIGHUP)
        DispatchQueue.global(qos: .utility).async {
            var status: Int32 = 0
            waitpid(pid, &status, 0)
        }
    }

    func focus() {
        terminalView.window?.makeFirstResponder(terminalView)
    }

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {
        _ = (source, newCols, newRows)
    }

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            delegate?.terminalSessionTitleDidChange(self, title: title)
        }
    }

    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        Task { @MainActor [weak self] in
            guard let self, let directory, !directory.isEmpty else { return }
            startDirectory = directory
        }
    }

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if failedToStart { return }
            Log.terminal.info("pane=\(paneID, privacy: .public) shell exited code=\(exitCode?.description ?? "nil")")
            delegate?.terminalSessionDidExit(self)
        }
    }
}