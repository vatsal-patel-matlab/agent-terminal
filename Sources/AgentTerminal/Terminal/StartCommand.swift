import AgentCore
import AppKit
import Foundation

/// Waits until the shell is ready, then types one start command. Step 7 reuses this.
@MainActor
final class StartCommand {
    static let notReadyMessage = "The shell was not ready. The start command was not run."

    private var timer: Timer?
    private var sent = false
    private var cancelled = false

    func start(
        command: String,
        session: TerminalPaneSession,
        paneOpen: @escaping () -> Bool,
        onTyped: @escaping () -> Void = {},
        onNotReady: @escaping () -> Void
    ) {
        stop()
        sent = false
        cancelled = false
        let deadline = Date().addingTimeInterval(GitLimits.startCommandTimeout)
        timer = Timer.scheduledTimer(withTimeInterval: GitLimits.startCommandPoll, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick(
                    command: command, session: session, deadline: deadline,
                    paneOpen: paneOpen, onTyped: onTyped, onNotReady: onNotReady
                )
            }
        }
    }

    func noteUserTyped() {
        cancelled = true
        stop()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick(
        command: String,
        session: TerminalPaneSession,
        deadline: Date,
        paneOpen: () -> Bool,
        onTyped: () -> Void,
        onNotReady: () -> Void
    ) {
        if sent || cancelled { stop(); return }
        if !paneOpen() { stop(); return }
        if Date() >= deadline {
            stop()
            onNotReady()
            return
        }
        guard session.bracketedPasteMode else { return }
        sent = true
        stop()
        PromptSender.send(command, to: session.terminalView)
        onTyped()
        Log.git.info("pane=\(session.paneID, privacy: .public) start command typed")
    }
}
