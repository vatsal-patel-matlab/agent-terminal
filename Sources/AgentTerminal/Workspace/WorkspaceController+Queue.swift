import AgentCore
import AppKit

extension WorkspaceController {
    func openQueueComposer() {
        let pane = model.focusedPane
        if store.status(of: pane) == .noAgent {
            showQueueProblem("Start Claude in this tab first.")
            return
        }
        if composerPane == pane {
            submitComposer()
            return
        }
        composerPane = pane
        refreshUI()
        paneLayout.chrome(of: pane)?.focusComposer()
    }

    func confirmQuit() -> Bool {
        let running = anyRunningCommand()
        let queued = queue.queuedCount
        let comments = review.commentCount
        let continues = waitingContinues
        guard running || queued > 0 || comments > 0 || continues > 0 else { return true }
        var parts = [CloseConfirmation.detail(running: running, queued: queued, tabs: queue.tabsWithQueue)]
        if comments > 0 {
            parts.append(comments == 1 ? "1 unsent review comment will be lost." : "\(comments) unsent review comments will be lost.")
        }
        if continues > 0 {
            parts.append("\(continues == 1 ? "1 agent" : "\(continues) agents") will not continue when the usage limit resets.")
        }
        return CloseConfirmation.confirmClose(
            message: "Quit Agent Terminal?",
            detail: parts.filter { !$0.isEmpty }.joined(separator: " ")
        )
    }

    func confirmClose(_ pane: PaneID) -> Bool {
        let running = sessions[pane]?.hasRunningCommand() == true
        let queued = queue.queue(of: pane).items.count
        guard running || queued > 0 else { return true }
        var detail = CloseConfirmation.detail(running: running, queued: queued, tabs: queued > 0 ? 1 : 0)
        if gitMonitor?.snapshot(for: pane) != nil {
            let extra = "The branch and its files stay. You find them in the Git panel."
            detail = detail.isEmpty ? extra : "\(detail) \(extra)"
        }
        return CloseConfirmation.confirmClose(
            message: "Close \"\(model.title(of: pane))\"?",
            detail: detail
        )
    }

    func handleQueueKey(_ event: NSEvent) -> Bool {
        guard !dashboardVisible, event.window === window, expandedQueues.contains(model.focusedPane) else { return false }
        let option = event.modifierFlags.contains(.option)
        guard option, event.keyCode == 126 || event.keyCode == 125 else { return false }
        let pane = model.focusedPane
        guard let chrome = paneLayout.chrome(of: pane), let id = chrome.selectedPrompt else { return true }
        queue.move(id, by: event.keyCode == 126 ? -1 : 1, pane: pane)
        refreshUI()
        return true
    }

    private func submitComposer() {
        guard let pane = composerPane else { return }
        let text = composerDrafts[pane] ?? ""
        if let editing = editingPrompt, editing.pane == pane {
            if let problem = queue.edit(editing.id, text: text, pane: pane) {
                showQueueProblem(QueueText.message(for: problem))
                return
            }
            editingPrompt = nil
        } else if let problem = queue.add(text, to: pane) {
            showQueueProblem(QueueText.message(for: problem))
            return
        }
        composerDrafts[pane] = ""
        composerPane = nil
        refreshUI()
        sessions[pane]?.focus()
    }

    private func showQueueProblem(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func promptEdit(_ id: UUID, pane: PaneID) {
        guard let item = queue.queue(of: pane).items.first(where: { $0.id == id }) else { return }
        editingPrompt = (pane, id)
        composerDrafts[pane] = item.text
        composerPane = pane
        refreshUI()
        paneLayout.chrome(of: pane)?.focusComposer()
    }
}

extension WorkspaceController {
    func paneLayoutView(_ view: PaneLayoutView, queueOf paneID: PaneID) -> PromptQueue {
        queue.queue(of: paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, didToggleQueue paneID: PaneID) {
        if expandedQueues.contains(paneID) {
            expandedQueues.remove(paneID)
        } else {
            expandedQueues.insert(paneID)
        }
        refreshUI()
    }

    func paneLayoutView(_ view: PaneLayoutView, didPauseQueue paneID: PaneID) {
        queue.pause(paneID)
        refreshUI()
    }

    func paneLayoutView(_ view: PaneLayoutView, didResumeQueue paneID: PaneID) {
        queue.resume(paneID)
        refreshUI()
    }

    func paneLayoutView(_ view: PaneLayoutView, didSendNow paneID: PaneID) {
        queue.sendNow(paneID)
        refreshUI()
    }

    func paneLayoutView(_ view: PaneLayoutView, didSendAgain paneID: PaneID) {
        queue.sendAgain(paneID)
        refreshUI()
    }

    func paneLayoutView(_ view: PaneLayoutView, didRemoveFirst paneID: PaneID) {
        if let id = queue.queue(of: paneID).items.first?.id {
            queue.remove(id, pane: paneID)
        }
        refreshUI()
    }

    func paneLayoutView(_ view: PaneLayoutView, didAddPrompt paneID: PaneID) {
        focusPane(paneID)
        openQueueComposer()
    }

    func paneLayoutView(_ view: PaneLayoutView, didRemovePrompt id: UUID, paneID: PaneID) {
        queue.remove(id, pane: paneID)
        refreshUI()
    }

    func paneLayoutView(_ view: PaneLayoutView, didEditPrompt id: UUID, paneID: PaneID) {
        promptEdit(id, pane: paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, queueExpanded paneID: PaneID) -> Bool {
        expandedQueues.contains(paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, composerOpen paneID: PaneID) -> Bool {
        composerPane == paneID
    }

    func paneLayoutView(_ view: PaneLayoutView, composerText paneID: PaneID) -> String {
        composerDrafts[paneID] ?? ""
    }

    func paneLayoutView(_ view: PaneLayoutView, composerChanged text: String, paneID: PaneID) {
        composerDrafts[paneID] = text
    }

    func paneLayoutView(_ view: PaneLayoutView, didCloseComposer paneID: PaneID) {
        composerPane = nil
        // The text of an edit belongs to that prompt. Kept, it would be added again as a new one.
        if editingPrompt?.pane == paneID { composerDrafts[paneID] = nil }
        editingPrompt = nil
        refreshUI()
        sessions[paneID]?.focus()
    }

    func paneLayoutView(_ view: PaneLayoutView, didMovePrompt id: UUID, by offset: Int, paneID: PaneID) {
        queue.move(id, by: offset, pane: paneID)
        refreshUI()
    }
}
