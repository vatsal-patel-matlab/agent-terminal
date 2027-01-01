import AgentCore
import AppKit

extension WorkspaceController {
    func applyAppearance(from old: AppSettings, to new: AppSettings) {
        applyAppearance()
    }

    /// At the start, after a change of the settings, and when the Mac itself changes its look.
    func applyAppearance() {
        appearance.showTheme()
        sessions.values.forEach(applyLook)
    }

    func applyLook(to session: TerminalPaneSession) {
        session.terminalView.apply(appearance.terminalLook(of: session.paneID, textSize: generalTextSize))
    }

    /// One text size for all terminals, which each terminal can differ from.
    func attachTextSize(_ settings: TextSizeSettings) {
        textSize = settings
        settings.onChange = { [weak self] in
            guard let self else { return }
            sessions.values.forEach(applyLook)
        }
    }

    private var generalTextSize: Double { Double(textSize?.points ?? TextSizeRule.normal) }

    /// Only the pane with the keyboard, and only until it closes.
    func changeTextSize(by points: Double) {
        guard let session = textSizeSession else { return }
        appearance.changeTextSize(of: session.paneID, by: points, general: generalTextSize)
        applyLook(to: session)
    }

    func resetTextSize() {
        guard let session = textSizeSession else { return }
        appearance.resetTextSize(of: session.paneID)
        applyLook(to: session)
    }

    /// While the keyboard is in a field of the pane, its terminal counts too.
    private var textSizeSession: TerminalPaneSession? {
        typingSession ?? (dashboardVisible ? nil : focusedSession())
    }
}
