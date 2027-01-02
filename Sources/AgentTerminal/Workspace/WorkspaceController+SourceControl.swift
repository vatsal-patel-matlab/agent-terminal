import AppKit

/// What the Changes page needs from the window: agents, questions and a fresh look at Git.
extension WorkspaceController {
    func connectSourceControl() {
        let source = review.source
        source.isAgentWorking = { [weak self] path in
            guard let self else { return false }
            return agents(in: path).contains { self.store.status(of: $0).isMidTurn }
        }
        source.nextStep = { [weak self] path in
            // Starting Claude and deleting the folder are no steps of the commit in front of you.
            guard let action = self?.worktreeRow(at: path)?.step.action, action != .startClaude, action != .remove else { return nil }
            return action
        }
        source.perform = { [weak self] action, path in self?.perform(action, on: path) }
        source.confirm = { [weak self] question in
            guard let self else { return false }
            let isYes = await askGit(
                question.text, detail: question.detail, button: question.button, destroys: question.destroys
            )
            // A closed sheet leaves the keyboard nowhere.
            review.panel.focusFiles()
            return isYes
        }
        source.askName = { [weak self] question in
            guard let self else { return nil }
            let name = await askGitName(question)
            review.panel.focusFiles()
            return name
        }
        source.onChanged = { [weak self] in
            self?.refreshGit()
            Task { await self?.review.sourceChanged() }
        }
    }

    /// Nil when it was cancelled.
    func askGitName(_ question: SourceControlController.Question) async -> String? {
        guard let window else { return nil }
        let alert = NSAlert()
        alert.messageText = question.text
        alert.informativeText = question.detail
        alert.addButton(withTitle: question.button)
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "feature/login"
        field.setAccessibilityLabel(question.text)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn ? field.stringValue : nil
    }
}
