import AgentCore
import AppKit

extension WorkspaceController: TabStripViewDelegate {
    func tabStripView(_ view: TabStripView, didSelect paneID: PaneID) {
        focusPane(paneID)
    }

    func tabStripView(_ view: TabStripView, didRequestClose paneID: PaneID) {
        closeTab(paneID)
    }

    func tabStripView(_ view: TabStripView, didRename paneID: PaneID, title: String) {
        model.rename(paneID, to: title)
        refreshUI()
    }

    func tabStripView(_ view: TabStripView, didDrag paneID: PaneID, over location: TabDragLocation) {
        if case .outside = location {
            showAnotherTabIfAlone(paneID)
        }
        paneLayout.showDropHighlight(dropTarget(for: paneID, at: location))
    }

    func tabStripView(_ view: TabStripView, didDrop paneID: PaneID, at location: TabDragLocation) {
        paneLayout.showDropHighlight(nil)
        if case .gap(let gap) = location {
            model.moveTab(paneID, toGap: gap, hiding: panesInAgentList)
        } else if let target = dropTarget(for: paneID, at: location) {
            model.move(paneID, beside: target.paneID, edge: target.edge)
        }
        focusPane(paneID)
    }

    private func dropTarget(for paneID: PaneID, at location: TabDragLocation) -> PaneDropTarget? {
        guard case .outside(let point) = location,
              let target = paneLayout.dropTarget(at: point), target.paneID != paneID
        else { return nil }
        return target
    }

    /// Dragging the tab you are looking at needs another tab on screen to drop it beside.
    private func showAnotherTabIfAlone(_ paneID: PaneID) {
        guard model.selectedGroup.paneIDs() == [paneID], model.groups.count > 1 else { return }
        let index = model.selectedGroupIndex
        focusPane(model.groups[index > 0 ? index - 1 : 1].focusedPaneID)
    }

    func tabStripViewDidRequestNewTab(_ view: TabStripView) {
        newTab()
    }

    func tabStripViewDidRequestSplitRight(_ view: TabStripView) {
        splitRight()
    }

    func tabStripViewDidRequestSplitDown(_ view: TabStripView) {
        splitDown()
    }

    func tabStripViewDidRequestSearch(_ view: TabStripView) {
        showPalette()
    }

    func tabStripViewDidRequestBrowser(_ view: TabStripView) {
        toggleBrowser()
    }

    func tabStripViewDidRequestAgents(_ view: TabStripView) {
        toggleDashboard()
    }

    func tabStripView(_ view: TabStripView, didRequestGoal paneID: PaneID) {
        let alert = NSAlert()
        alert.messageText = "Goal for \(model.title(of: paneID))"
        alert.informativeText = "A short name, such as Spring launch. Leave it empty for none."
        let field = NSTextField(string: goal(of: paneID) ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        setGoal(field.stringValue, for: paneID)
    }
}

extension WorkspaceController: PaneLayoutViewDelegate {
    func paneLayoutView(_ view: PaneLayoutView, didSelect paneID: PaneID) {
        focusPane(paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, didRequestClose paneID: PaneID) {
        closeTab(paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, titleOf paneID: PaneID) -> String {
        model.title(of: paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, statusOf paneID: PaneID) -> AgentStatus {
        store.status(of: paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, sessionFor paneID: PaneID) -> TerminalPaneSession? {
        sessions[paneID]
    }

    func paneLayoutView(_ view: PaneLayoutView, didResizeSplitBefore paneID: PaneID, ratio: Double) {
        model.updateRatio(splitBefore: paneID, ratio: ratio)
    }

    func paneLayoutView(_ view: PaneLayoutView, gitOf paneID: PaneID) -> PaneGitBarState {
        gitBarState(for: paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, didRequestReview paneID: PaneID) {
        openReview(for: paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, didRequestNewTask paneID: PaneID) {
        presentNewTask()
    }

    func paneLayoutView(_ view: PaneLayoutView, offersResume paneID: PaneID) -> Bool {
        offersResume(paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, limitStateOf paneID: PaneID) -> LimitContinue.State? {
        limitState(of: paneID)
    }

    func paneLayoutView(_ view: PaneLayoutView, didAnswerContinue continues: Bool, paneID: PaneID) {
        setContinue(continues, in: [paneID])
    }

    func paneLayoutView(_ view: PaneLayoutView, didAnswerResume resume: Bool, paneID: PaneID) {
        focusPane(paneID)
        if resume { resumeClaude(in: paneID) } else { dismissResume(in: paneID) }
        focusTerminal()
    }

    func paneLayoutViewDidRequestAllPanes(_ view: PaneLayoutView) {
        toggleFocusMode()
    }
}

extension WorkspaceController: TerminalPaneSessionDelegate {
    func terminalSessionDidExit(_ session: TerminalPaneSession) {
        guard sessions[session.paneID] === session else { return }
        removePane(session.paneID)
    }

    func terminalSessionWasClicked(_ session: TerminalPaneSession) {
        // On the Agents page the click stays there.
        guard !dashboardVisible else { return }
        focusPane(session.paneID)
    }

    func terminalSessionDidPaste(_ session: TerminalPaneSession) {
        store.handlePaste(pane: session.paneID)
        autoResumes.remove(session.paneID)
    }

    func terminalSessionTitleDidChange(_ session: TerminalPaneSession, title: String) {
        model.rename(session.paneID, to: TerminalTitle.withoutActivitySymbol(title))
        refreshUI()
    }
}
