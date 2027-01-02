import AgentCore
import AppKit

/// Connects the workspace rules to the views and the running shells.
@MainActor
final class WorkspaceController: NSObject {
    var model = WorkspaceModel()
    var sessions: [PaneID: TerminalPaneSession] = [:]
    var browser: BrowserPage?
    var browserTurn = BrowserTurn()
    let browserSettings: BrowserSettings
    var showSettings: () -> Void = {}
    var showShortcuts: () -> Void = {}
    var showPalette: () -> Void = {}
    var textSize: TextSizeSettings?
    private var keyboardPane: PaneID?
    /// Called with the panes the user can see now.
    var onLookedAt: (([PaneID]) -> Void)?
    var onPaneClosed: ((PaneID) -> Void)?
    let store: AgentStore
    let socketPath: String?
    let settings: SettingsStore
    private(set) lazy var queue = QueueController(workspace: self)
    private(set) lazy var appearance = AppearanceController(settings: settings)
    var expandedQueues: Set<PaneID> = []
    var composerPane: PaneID?
    var composerDrafts: [PaneID: String] = [:]
    var editingPrompt: (pane: PaneID, id: UUID)?

    let tabStrip = TabStripView()
    let paneLayout = PaneLayoutView()
    private(set) lazy var gitPanel = GitPanelView(review: review.panel)
    let sidebar = SidebarView()
    var sidebarWidthConstraint: NSLayoutConstraint?
    var paneLayoutLeading: NSLayoutConstraint?
    /// Only while its edge is dragged. After that the width is in the settings.
    var sidebarDragWidth: Double?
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
    /// Commits that were merged here, so their branches can say so.
    var mergedCommits: Set<String> = []
    /// Tabs in which Claude was started and has not reported yet.
    var startingAgents: [PaneID: StartingAgent] = [:]
    /// Conversations that were open when the app closed. Claude starts only when the user asks for it, or chose that in Settings.
    var resumeOffers: [PaneID: SavedSession] = [:]
    /// Restored tabs whose Claude still has to be resumed by itself. Typing in one takes it out.
    var autoResumes: Set<PaneID> = []
    /// Newest last.
    var closedTabs: [ClosedTab] = []
    /// Nil in tests, so they never touch the user's files.
    var tabMemory: TabMemory?
    var layouts: SavedItemLibrary<SavedLayout>?
    var prompts: SavedItemLibrary<SavedPrompt>?
    let formSheet = FormSheet()
    let newTaskSheet = NewTaskSheet()
    let mergeSheet = MergeSheet()
    let planSheet = BranchPlanSheet()
    let mergeController = MergeController(runner: .shared)
    let testRunner = TestRunner()
    let accounts: ClaudeAccounts
    /// Shows what Connect changes, and asks.
    var connectClaude: () -> Void = {}
    /// The Agents page is in front of the tabs. It shows the terminal of the chosen agent.
    var dashboardVisible = false
    var dashboardReturnPane: PaneID?
    /// Shows one pane of a tab. The others run on.
    var isFocusMode = false
    var zen = ZenMode()
    /// Set when zen mode began on the Agents page.
    var zenReturn: ZenReturn?
    let zenNotice = ZenNoticeButton()
    /// Last Stop message of each pane, kept until the next one or until the pane closes.
    var lastMessages: [PaneID: String] = [:]
    var usage = UsageBoard()
    var limitContinue = LimitContinue()
    var onLimitContinueChange: () -> Void = {}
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
    var tabStripHeight: NSLayoutConstraint?
    var gitPanelGaps: [NSLayoutConstraint] = []
    static let gitPanelWidthKey = "gitPanelWidth"
    static let gitPanelMinWidth: CGFloat = 340

    var homeDirectory: String {
        FileManager.default.homeDirectoryForCurrentUser.path
    }

    /// Without settings of its own, as in tests, it uses the defaults and saves nothing.
    init(
        store: AgentStore, socketPath: String?, accounts: ClaudeAccounts, browserSettings: BrowserSettings,
        settings: SettingsStore? = nil
    ) {
        self.browserSettings = browserSettings
        self.store = store
        self.accounts = accounts
        self.socketPath = socketPath
        self.settings = settings ?? SettingsStore()
        super.init()
        self.settings.observe { [weak self] old, new in self?.settingsChanged(from: old, to: new) }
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
        appearance.attach(to: window) { [weak self] in self?.applyAppearance() }
        Motion.isWanted = settings.settings.animates
        applyAppearance()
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
            paneLayout.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            paneLayout.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            gitPanel.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
        ])
        gitPanelGaps = [
            content.trailingAnchor.constraint(equalTo: gitPanel.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: gitPanel.bottomAnchor),
        ]
        NSLayoutConstraint.activate(gitPanelGaps)
        paneLayoutTrailing = paneLayout.trailingAnchor.constraint(equalTo: content.trailingAnchor)
        paneLayoutTrailing?.isActive = true
        gitPanelWidthConstraint = gitPanel.widthAnchor.constraint(equalToConstant: gitPanelWidth)
        gitPanelWidthConstraint?.isActive = true
        gitPanelFillConstraint = gitPanel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Theme.paneGap)
        connectGitPanel()
        connectBrowser()
        attachSidebar(to: content)
        applyDensity()
        showShortcutKeys()
        connectZenMode(to: window, content: content)
    }

    /// Opens the tabs of the last time, or else a first tab. Each folder that the app was started with gets a tab too.
    func bootstrapIfNeeded(folders: [String] = []) {
        guard !didBootstrap else { return }
        didBootstrap = true
        let restored = restoreTabs()
        if !restored { startSession(model.focusedPane, directory: folders.first ?? homeDirectory) }
        refreshAfterUserFocus()
        folders.dropFirst(restored ? 0 : 1).forEach { newTab(in: $0) }
        tabMemory?.start { [weak self] in self?.savedWorkspace() }
    }

    /// The Agents page lists these itself, so its tab bar leaves them out.
    var panesInAgentList: Set<PaneID> {
        guard dashboardVisible else { return [] }
        return Set(model.tabs.filter { store.status(of: $0) != .noAgent || isStarting($0) })
    }

    func refreshUI() {
        let stage = stage
        tabStrip.reload(groups: model.shownGroups(hiding: panesInAgentList).map { group in
            group.map { pane in
                TabItem(
                    paneID: pane,
                    title: model.title(of: pane),
                    isFocused: !dashboardVisible && pane == model.focusedPane,
                    isVisible: !dashboardVisible && stage.panes.contains(pane),
                    status: store.status(of: pane),
                    queueCount: queue.queue(of: pane).items.count,
                    queuePaused: queue.queue(of: pane).isPaused
                )
            }
        }, agentsSelected: dashboardVisible)
        paneLayout.isHidden = hidesPanes
        let rebuilt = dashboardVisible
            ? false : paneLayout.show(stage, focused: model.focusedPane, animated: Motion.isAllowed)
        window?.title = dashboardVisible ? "Agents" : model.title(of: model.focusedPane)
        // The page may have had this terminal, and then it lost the keyboard.
        if dashboardVisible { keyboardPane = nil }
        if !dashboardVisible, rebuilt || keyboardPane != model.focusedPane {
            keyboardPane = model.focusedPane
            focusedSession()?.focus()
        }
        refreshSidebar()
        refreshZenNotice()
    }

    // MARK: Tabs and splits

    func newTab(in folder: String? = nil) {
        dashboardVisible = false
        let pane = PaneID()
        startSession(pane, directory: folder ?? directoryForNewPane())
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
        guard !dashboardVisible else { return }
        let pane = PaneID()
        startSession(pane, directory: directoryForNewPane())
        model.splitFocused(axis: axis, newPane: pane)
        refreshAfterUserFocus()
    }

    /// On the Agents page no tab is in front, so the page closes and not a tab that nobody sees.
    func closeFocusedTab() {
        guard !dashboardVisible else { return toggleDashboard() }
        closeTab(model.focusedPane)
    }

    func closeTab(_ pane: PaneID) {
        if !confirmClose(pane) { return }
        closeByUser(pane)
    }

    /// Stop always asks, even when the shell looks idle. Never answers a waiting request.
    func stopAgent(_ pane: PaneID) {
        var detail = "Its Claude session ends. Its files stay."
        if let reopen = settings.shortcuts.shortcut(for: .reopenTab) {
            detail += " \(reopen.symbols) opens the tab again and offers to go on with the conversation."
        }
        let queued = queue.queue(of: pane).items.count
        if queued > 0 {
            detail += queued == 1 ? " 1 queued prompt will be lost." : " \(queued) queued prompts will be lost."
        }
        guard CloseConfirmation.confirmClose(
            message: "Close \"\(model.title(of: pane))\"?",
            detail: detail
        ) else { return }
        closeByUser(pane)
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
        let tabs = model.shownGroups(hiding: panesInAgentList).flatMap { $0 }
        guard tabs.indices.contains(index) else { return }
        focusPane(tabs[index])
    }

    func focusPane(_ pane: PaneID) {
        dashboardVisible = false
        model.focus(pane)
        refreshAfterUserFocus()
    }

    func toggleDashboard() {
        leaveZenMode()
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
        leaveZenMode()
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

    /// The Agents page can answer too, so there it only chooses the agent.
    func focusNextWaitingAgent() {
        if dashboardVisible, let dashboard {
            guard let pane = AgentOverview(store.summaries).next(after: dashboard.selectedPane() ?? model.focusedPane) else { return }
            dashboard.model.page = .conversation
            dashboard.open(pane.rawValue.uuidString)
            return
        }
        guard let pane = AgentOverview(store.summaries).next(after: model.focusedPane) else { return }
        focusPane(pane)
    }

    func noteQuitting() {
        isQuitting = true
    }

    func isOnScreen(_ pane: PaneID) -> Bool {
        isWindowSeen && isInFront(pane)
    }

    /// The Agents page covers every terminal but its own.
    func isInFront(_ pane: PaneID) -> Bool {
        panesInFront.contains(pane)
    }

    private var panesInFront: [PaneID] {
        dashboardVisible ? [dashboard?.shownTerminal].compactMap { $0 } : stage.panes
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
    func noteLookedAt() {
        let front = panesInFront
        guard isWindowSeen, let viewed = dashboardVisible ? front.first : model.focusedPane else { return }
        store.handleViewed(pane: viewed)
        onLookedAt?(front)
    }

    func refreshAfterUserFocus() {
        refreshGit()
        refreshUI()
        refreshGitPanel()
        layoutGitPanel()
        refreshDashboard()
        // Last, because only now it is known which terminal the Agents page shows.
        noteLookedAt()
    }

    func moveFocus(direction: FocusDirection) {
        if dashboardVisible {
            dashboard?.moveFocus(direction)
            return
        }
        if moveFocusThroughSidebar(direction) { return }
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
    func handleKeyDown(_ event: NSEvent) -> Bool {
        if handleQueueKey(event) || handleDashboardKey(event) { return true }
        let lineKey = Shortcut(event: event).flatMap(LineKey.bytes)
        guard event.window === window,
              let session = typingSession,
              !session.terminalView.hasMarkedText(),
              let key = lineKey == nil ? PaneKeyMapping.paneKey(from: event) : .other
        else { return false }
        if key == .submit, !session.hasRunningCommand(), store.status(of: session.paneID) != .noAgent {
            store.handleProcessGone(pane: session.paneID)
            return false
        }
        store.handleKey(key, pane: session.paneID)
        startCommands[session.paneID]?.noteUserTyped()
        autoResumes.remove(session.paneID)
        // Typing before the start command cancels it.
        if startingAgents[session.paneID]?.typedAt == nil { startingAgents[session.paneID] = nil }
        guard let lineKey else { return false }
        session.terminalView.send(data: lineKey[...])
        return true
    }
}
