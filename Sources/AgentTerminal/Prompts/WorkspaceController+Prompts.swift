import AgentCore
import AppKit

/// Saved prompts, one prompt for several agents, and Claude's last answer.
extension WorkspaceController {
    /// The focused terminal, or on the Agents page the chosen one.
    private var chosenPane: PaneID? {
        dashboardVisible ? dashboard?.selectedPane() : model.focusedPane
    }

    /// Nil for a plain shell. A prompt would run there as a command.
    var chosenAgent: PaneID? {
        chosenPane.flatMap { store.status(of: $0) == .noAgent ? nil : $0 }
    }

    // MARK: Saved prompts

    func sendSavedPrompt(_ name: String) {
        guard let pane = chosenAgent, let prompt = prompts?.all.first(where: { $0.name == name }) else { return }
        _ = deliver(prompt.text, to: pane)
    }

    func presentSavePrompt() {
        guard let window, let prompts else { return }
        let form = SavePromptForm(
            takenNames: Set(prompts.all.map(\.name)),
            onSave: { [weak self] prompt in
                self?.formSheet.close()
                self?.changeSaved(prompts, noun: "prompt") { await $0.save(prompt) }
            },
            onCancel: { [weak self] in self?.formSheet.close() }
        )
        formSheet.present(form, on: window)
    }

    func deletePrompt(_ name: String) {
        deleteSaved(name, from: prompts, noun: "prompt", detail: nil)
    }

    // MARK: Last answer

    var lastAnswer: String? {
        chosenPane.flatMap { lastMessages[$0] }.flatMap { $0.isEmpty ? nil : $0 }
    }

    func copyLastAnswer() {
        lastAnswer.map(NSPasteboard.general.replace)
    }

    // MARK: Several agents

    var hasAgents: Bool { !store.summaries.isEmpty }

    func presentSendToSeveral() {
        guard let window, hasAgents else { return }
        let agents = model.tabs.filter { store.status(of: $0) != .noAgent }.map { pane in
            SendToSeveralForm.Agent(
                id: pane, title: model.title(of: pane), folder: folder(of: pane), status: store.status(of: pane)
            )
        }
        let form = SendToSeveralForm(
            agents: agents,
            onSend: { [weak self] text, panes in
                self?.formSheet.close()
                self?.send(text, toSeveral: panes)
            },
            onCancel: { [weak self] in self?.formSheet.close() }
        )
        formSheet.present(form, on: window)
    }

    /// Looks at each status again, because it can change while the sheet is open.
    private func send(_ text: String, toSeveral panes: [PaneID]) {
        let problems = panes.filter { store.status(of: $0) != .noAgent }.compactMap { pane in
            deliveryProblem(text, to: pane).map { "\(model.title(of: pane)): \($0)" }
        }
        guard !problems.isEmpty else { return }
        Task {
            let title = problems.count == 1 ? "1 agent did not get the prompt." : "\(problems.count) agents did not get the prompt."
            if await askGit(title, detail: problems.joined(separator: "\n"), button: "Copy Prompt", cancel: "OK") {
                NSPasteboard.general.replace(with: text)
            }
        }
    }
}
