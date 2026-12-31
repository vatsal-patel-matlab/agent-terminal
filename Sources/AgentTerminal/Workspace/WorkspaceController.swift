import AgentCore
import AppKit

/// Connects the workspace rules to the views and the running shells.
@MainActor
final class WorkspaceController: NSObject {
    var model = WorkspaceModel()
    var sessions: [PaneID: TerminalPaneSession] = [:]
    private var keyboardPane: PaneID?
    /// Called with the panes the user can see now.
    var onLookedAt: (([PaneID]) -> Void)?
    var onPaneClosed: ((PaneID) -> Void)?
    let store: AgentStore
    let socketPath: String?
    private(set) lazy var queue = QueueController(workspace: self)
    var expandedQueues: Set<PaneID> = []
    var composerPane: PaneID?
    var composerDrafts: [PaneID: String] = [:]
    var editingPrompt: (pane: PaneID, id: UUID)?

    let tabStrip = TabStripView()
    let paneLayout = PaneLayoutView()
    private(set) lazy var gitPanel = GitPanelView(review: review.panel)
    weak var window: NSWindow?
    var gitMonitor: RepositoryMonitor?
    var showGitBar = true
    var gitPanelVisible = false
    var gitPanelFillsWindow = false
    var gitPanelWidth = WorkspaceController.gitPanelMinWidth
    let review = ReviewController(loader: DiffLoader(runner: .shared))
    /// What the review page follows: another tab or another folder moves it, a refresh does not.
    var reviewSource: (pane: PaneID, worktree: String)?
    var startCommands: [PaneID: StartCommand] = [:]
    var pendingTasks: [PaneID: PendingGitTask] = [:]
    let newTaskSheet = NewTaskSheet()
    let mergeSheet = MergeSheet()
    let mergeController = MergeController(runner: .shared)
    let testRunner = TestRunner()
    var isClaudeConnected: () -> Bool = { false }
    /// The Agents page is in front of the terminals. Shells keep running.
    var dashboardVisible = false
    var dashboardReturnPane: PaneID?
    /// Last Stop message of each pane, kept until the next one or until the pane closes.
    var lastMessages: [PaneID: String] = [:]
    var dashboard: DashboardController?
    var handoffSheet: HandoffSheet?
    var handoffSource: PaneID?
    var onHealthNote: ((PaneID, String) -> Void)?
    var pendingRemoteStart: Set<UUID> = []
    /// A handoff starts in the worktree of the first agent, so it begins with that agent's commits.
    var startFolders: [UUID: String] = [:]
    private(set) var isQuitting = false
    /// Passed or not, by commit id.
    var testResults: [String: Bool] = [:]
    private var didBootstrap = false
    private var keyMonitor: Any?
    var paneLayoutTrailing: NSLayoutConstraint?
    var gitPanelWidthConstraint: NSLayoutConstraint?
    var gitPanelFillConstraint: NSLayoutConstraint?
    static let gitPanelWidthKey = "gitPanelWidth"
    static let gitPanelMinWidth: CGFloat = 340

    var homeDirectory: String {
        FileManager.default.homeDirectoryForCurrentUser.path
    }

    init(store: AgentStore, socketPath: String?) {
        self.store = store
        self.socketPath = socketPath
        super.init()
        tabStrip.delegate = self
        paneLayout.delegate = self
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyDown(event) == true ? nil : event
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
        gitPanel.translatesAutoresizingMaskIntoConstraints = false
        gitPanel.isHidden = true
        content.addSubview(tabStrip)
        content.addSubview(paneLayout)
        content.addSubview(gitPanel)
        gitPanelWidth = max(Self.gitPanelMinWidth, CGFloat(UserDefaults.standard.double(forKey: Self.gitPanelWidthKey)))
        NSLayoutConstraint.activate([
            tabStrip.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            tabStrip.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            tabStrip.topAnchor.constraint(equalTo: content.topAnchor),
            tabStrip.heightAnchor.constraint(equalToConstant: TabStripView.height),
            paneLayout.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            paneLayout.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            paneLayout.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            gitPanel.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            gitPanel.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            gitPanel.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        paneLayoutTrailing = paneLayout.trailingAnchor.constraint(equalTo: content.trailingAnchor)
        paneLayoutTrailing?.isActive = true
        gitPanelWidthConstraint = gitPanel.widthAnchor.constraint(equalToConstant: gitPanelWidth)
        gitPanelWidthConstraint?.isActive = true
        gitPanelFillConstraint = gitPanel.leadingAnchor.constraint(equalTo: content.leadingAnchor)
        connectGitPanel()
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
                    isFocused: !dashboardVisible && pane == model.focusedPane,
                    isVisible: !dashboardVisible && visible.contains(pane),
                    status: store.status(of: pane),
                    queueCount: queue.queue(of: pane).items.count,
                    queuePaused: queue.queue(of: pane).isPaused
                )
            }
        }, agentsSelected: dashboardVisible)
        paneLayout.isHidden = dashboardVisible
        let rebuilt = dashboardVisible ? false : paneLayout.show(model.selectedGroup)
        window?.title = dashboardVisible ? "Agents" : model.title(of: model.focusedPane)
        if !dashboardVisible, rebuilt || keyboardPane != model.focusedPane {
            keyboardPane = model.focusedPane
            focusedSession()?.focus()
        }
    }

    // MARK: Tabs and splits

    func newTab() {
        dashboardVisible = false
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

    func closeTab(_ pane: PaneID) {
        if !confirmClose(pane) { return }
        removePane(pane)
    }

    /// Stop always asks, even when the shell looks idle. Never answers a waiting request.
    func stopAgent(_ pane: PaneID) {
        var detail = "The branch and its files stay. You find them in the Git panel."
        let queued = queue.queue(of: pane).items.count
        if queued > 0 {
            detail += queued == 1 ? " 1 queued prompt will be lost." : " \(queued) queued prompts will be lost."
        }
        guard CloseConfirmation.confirmClose(
            message: "Stop \"\(model.title(of: pane))\"?",
            detail: detail
        ) else { return }
        removePane(pane)
    }

    func removePane(_ pane: PaneID) {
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

    func focusPane(_ pane: PaneID) {
        dashboardVisible = false
        model.focus(pane)
        refreshAfterUserFocus()
    }

    func toggleDashboard() {
        if dashboardVisible {
            dashboardVisible = false
            if let pane = dashboardReturnPane, sessions[pane] != nil {
                model.focus(pane)
            }
            dashboardReturnPane = nil
        } else {
            dashboardReturnPane = model.focusedPane
            dashboardVisible = true
        }
        refreshAfterUserFocus()
        refreshDashboard()
    }

    func showDashboard() {
        if !dashboardVisible {
            dashboardReturnPane = model.focusedPane
            dashboardVisible = true
        }
        refreshAfterUserFocus()
        refreshDashboard()
    }

    /// Filled in by DashboardController once the views exist.
    var refreshDashboard: () -> Void = {}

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

    func noteQuitting() {
        isQuitting = true
    }

    func isOnScreen(_ pane: PaneID) -> Bool {
        isWindowSeen && isInFront(pane)
    }

    /// The Agents page covers every terminal.
    func isInFront(_ pane: PaneID) -> Bool {
        !dashboardVisible && model.selectedGroup.paneIDs().contains(pane)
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
    func refreshAfterUserFocus() {
        if isWindowSeen, !dashboardVisible {
            store.handleViewed(pane: model.focusedPane)
            onLookedAt?(model.selectedGroup.paneIDs())
        }
        gitMonitor?.paneFocused(model.focusedPane)
        gitMonitor?.setVisibility(
            visiblePanes: dashboardVisible ? [] : model.selectedGroup.paneIDs(),
            windowVisible: window?.occlusionState.contains(.visible) == true
        )
        refreshUI()
        refreshGitPanel()
        layoutGitPanel()
        refreshDashboard()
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

    /// True when the key was used here and must not reach the view.
    private func handleKeyDown(_ event: NSEvent) -> Bool {
        if handleQueueKey(event) || handleDashboardKey(event) { return true }
        guard event.window === window,
              let session = focusedSession(),
              window?.firstResponder === session.terminalView,
              !session.terminalView.hasMarkedText(),
              let key = PaneKeyMapping.paneKey(from: event)
        else { return false }
        if key == .submit, !session.hasRunningCommand(), store.status(of: session.paneID) != .noAgent {
            store.handleProcessGone(pane: session.paneID)
            return false
        }
        store.handleKey(key, pane: session.paneID)
        startCommands[session.paneID]?.noteUserTyped()
        return false
    }
}
