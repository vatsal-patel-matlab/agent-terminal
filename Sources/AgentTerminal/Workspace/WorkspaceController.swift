import AgentCore
import AppKit

/// Connects the workspace rules to the views and the running shells.
@MainActor
final class WorkspaceController: NSObject {
    private var model = WorkspaceModel()
    private var sessions: [PaneID: TerminalPaneSession] = [:]
    private var keyboardPane: PaneID?
    /// Called with the panes the user can see now.
    var onLookedAt: (([PaneID]) -> Void)?
    private let store: AgentStore
    private let socketPath: String?

    private let tabStrip = TabStripView()
    private let paneLayout = PaneLayoutView()
    private weak var window: NSWindow?
    private var didBootstrap = false
    private var keyMonitor: Any?

    private var homeDirectory: String {
        FileManager.default.homeDirectoryForCurrentUser.path
    }

    init(store: AgentStore, socketPath: String?) {
        self.store = store
        self.socketPath = socketPath
        super.init()
        tabStrip.delegate = self
        paneLayout.delegate = self
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyDown(event)
            return event
        }
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
    }

    func attach(to window: NSWindow) {
        guard self.window == nil, let content = window.contentView else { return }
        self.window = window
        tabStrip.translatesAutoresizingMaskIntoConstraints = false
        paneLayout.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(tabStrip)
        content.addSubview(paneLayout)
        NSLayoutConstraint.activate([
            tabStrip.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            tabStrip.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            tabStrip.topAnchor.constraint(equalTo: content.topAnchor),
            tabStrip.heightAnchor.constraint(equalToConstant: TabStripView.height),
            paneLayout.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            paneLayout.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            paneLayout.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            paneLayout.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    func bootstrapIfNeeded() {
        guard !didBootstrap else { return }
        didBootstrap = true
        startSession(model.focusedPane, directory: homeDirectory)
        refreshAfterUserFocus()
    }

    func refreshUI() {
        let visible = model.selectedGroup.paneIDs()
        tabStrip.reload(groups: model.groups.map { group in
            group.paneIDs().map { pane in
                TabItem(
                    paneID: pane,
                    title: model.title(of: pane),
                    isFocused: pane == model.focusedPane,
                    isVisible: visible.contains(pane),
                    status: store.status(of: pane)
                )
            }
        })
        let rebuilt = paneLayout.show(model.selectedGroup)
        window?.title = model.title(of: model.focusedPane)
        if rebuilt || keyboardPane != model.focusedPane {
            keyboardPane = model.focusedPane
            focusedSession()?.focus()
        }
    }

    // MARK: Tabs and splits

    func newTab() {
        let pane = PaneID()
        startSession(pane, directory: directoryForNewPane())
        model.addTab(pane)
        refreshAfterUserFocus()
    }

    func splitRight() {
        split(axis: .vertical)
    }

    func splitDown() {
        split(axis: .horizontal)
    }

    private func split(axis: SplitAxis) {
        let pane = PaneID()
        startSession(pane, directory: directoryForNewPane())
        model.splitFocused(axis: axis, newPane: pane)
        refreshAfterUserFocus()
    }

    func closeFocusedTab() {
        closeTab(model.focusedPane)
    }

    private func closeTab(_ pane: PaneID) {
        if sessions[pane]?.hasRunningCommand() == true,
           !CloseConfirmation.confirmClose(message: "Close \"\(model.title(of: pane))\"?") {
            return
        }
        removePane(pane)
    }

    private func removePane(_ pane: PaneID) {
        endSession(pane)
        model.close(pane)
        if sessions[model.focusedPane] == nil {
            startSession(model.focusedPane, directory: homeDirectory)
        }
        refreshAfterUserFocus()
    }

    func selectTab(index: Int) {
        let tabs = model.tabs
        guard tabs.indices.contains(index) else { return }
        focusPane(tabs[index])
    }

    private func focusPane(_ pane: PaneID) {
        model.focus(pane)
        refreshAfterUserFocus()
    }

    /// For clicks from outside the window. The pane may be closed by now.
    func openPane(_ pane: PaneID) {
        guard sessions[pane] != nil else {
            Log.app.debug("open pane ignored pane=\(pane, privacy: .public) reason=not open")
            return
        }
        focusPane(pane)
    }

    func focusNextWaitingAgent() {
        guard let pane = AgentOverview(store.summaries).next(after: model.focusedPane) else { return }
        focusPane(pane)
    }

    func isOnScreen(_ pane: PaneID) -> Bool {
        isWindowSeen && model.selectedGroup.paneIDs().contains(pane)
    }

    private var isWindowSeen: Bool {
        NSApp.isActive && window?.occlusionState.contains(.visible) == true
    }

    func place(of pane: PaneID) -> String {
        AlertText.place(
            folder: sessions[pane]?.currentWorkingDirectory() ?? "", home: homeDirectory, tab: model.title(of: pane)
        )
    }

    func noteWindowSeen() {
        refreshAfterUserFocus()
    }

    /// Focus can also move while the user is in another app. Then nothing was looked at.
    private func refreshAfterUserFocus() {
        if isWindowSeen {
            store.handleViewed(pane: model.focusedPane)
            onLookedAt?(model.selectedGroup.paneIDs())
        }
        refreshUI()
    }

    func moveFocus(direction: FocusDirection) {
        model.moveFocus(direction: direction)
        refreshAfterUserFocus()
    }

    func moveTabLeft() {
        moveFocusedTab(gapOffset: -1)
    }

    func moveTabRight() {
        moveFocusedTab(gapOffset: 2)
    }

    private func moveFocusedTab(gapOffset: Int) {
        guard let index = model.tabs.firstIndex(of: model.focusedPane) else { return }
        model.moveTab(model.focusedPane, toGap: index + gapOffset)
        refreshUI()
    }

    // MARK: Shells

    private func startSession(_ pane: PaneID, directory: String) {
        let session = TerminalPaneSession(paneID: pane, startDirectory: directory, socketPath: socketPath)
        session.delegate = self
        sessions[pane] = session
        store.add(pane: pane)
        session.startShell()
        Log.app.info("pane opened pane=\(pane, privacy: .public)")
    }

    private func endSession(_ pane: PaneID) {
        guard let session = sessions.removeValue(forKey: pane) else { return }
        store.remove(pane: pane)
        session.terminateShell()
        Log.app.info("pane closed pane=\(pane, privacy: .public)")
    }

    private func directoryForNewPane() -> String {
        focusedSession()?.currentWorkingDirectory() ?? homeDirectory
    }

    private func focusedSession() -> TerminalPaneSession? {
        sessions[model.focusedPane]
    }

    func anyRunningCommand() -> Bool {
        sessions.values.contains { $0.hasRunningCommand() }
    }

    func terminateAll() {
        Array(sessions.keys).forEach(endSession)
    }

    private func handleKeyDown(_ event: NSEvent) {
        guard event.window === window,
              let session = focusedSession(),
              window?.firstResponder === session.terminalView,
              !session.terminalView.hasMarkedText(),
              let key = PaneKeyMapping.paneKey(from: event)
        else { return }
        if key == .submit, !session.hasRunningCommand(), store.status(of: session.paneID) != .noAgent {
            store.handleProcessGone(pane: session.paneID)
            return
        }
        store.handleKey(key, pane: session.paneID)
    }
}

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
            model.moveTab(paneID, toGap: gap)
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
}

extension WorkspaceController: TerminalPaneSessionDelegate {
    func terminalSessionDidExit(_ session: TerminalPaneSession) {
        guard sessions[session.paneID] === session else { return }
        removePane(session.paneID)
    }

    func terminalSessionWasClicked(_ session: TerminalPaneSession) {
        focusPane(session.paneID)
    }

    func terminalSessionTitleDidChange(_ session: TerminalPaneSession, title: String) {
        model.rename(session.paneID, to: TerminalTitle.withoutActivitySymbol(title))
        refreshUI()
    }
}
