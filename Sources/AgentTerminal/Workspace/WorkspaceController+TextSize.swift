/// The size of the text in every terminal.
extension WorkspaceController {
    func attachTextSize(_ settings: TextSizeSettings) {
        textSize = settings
        settings.onChange = { [weak self] in
            guard let self else { return }
            sessions.values.forEach(applyTextSize)
        }
    }

    func applyTextSize(to session: TerminalPaneSession) {
        guard let textSize else { return }
        session.terminalView.setTextSize(textSize.points)
    }
}
