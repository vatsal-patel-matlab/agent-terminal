import AgentCore
import AppKit

extension WorkspaceController {
    /// Looks in the folder where the pane works, and then in the top folder of its worktree.
    func terminalSession(_ session: TerminalPaneSession, didClick paths: [PathInText], isLink: Bool) {
        let pane = session.paneID
        let folders = [
            gitMonitor?.folder(of: pane) ?? folder(of: pane), gitMonitor?.snapshot(for: pane)?.worktreePath,
        ].compactMap { $0 }.filter { $0.hasPrefix("/") }
        let home = homeDirectory
        Task {
            let file = await Task.detached { ClickedFile.find(paths, folders: folders, home: home) }.value
            if let file {
                Log.terminal.info("pane=\(pane, privacy: .public) file clicked opens=\(file.mayOpen, privacy: .public)")
                FileOpener.open(file)
            } else {
                Log.terminal.debug("pane=\(pane, privacy: .public) click ignored reason=no such local file")
                // It was underlined, so the user expects something.
                if isLink { NSSound.beep() }
            }
        }
    }
}
