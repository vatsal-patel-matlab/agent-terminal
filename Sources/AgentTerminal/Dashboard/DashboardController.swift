import AgentCore
import AppKit
import SwiftUI

/// Shows and hides the dashboard, and connects the buttons.
@MainActor
final class DashboardController {
    unowned let workspace: WorkspaceController
    let requests: RequestController
    let model = DashboardModelView()
    let host = DashboardHostView()
    var activity = ActivityLog()
    var health: [PaneID: HealthRule] = [:]
    var grouping: DashboardGrouping = .status
    /// What the list shows now, for keeping its order under the pointer.
    private var shown: DashboardModel?
    var selectedID: String?
    /// The work of the chosen row, so the choice follows it from a stopped agent to its worktree.
    private var selectedWorktree: String?
    /// The tab whose Git state was asked for last.
    private var followedPane: PaneID?
    let reviewBox = ViewBox()
    let terminalBox = ViewBox()
    let browserBox = ViewBox()
    /// The agent whose terminal is on this page now.
    private(set) var shownTerminal: PaneID?
    var tasks = TaskList()
    /// Why each waiting task waits, from the last look at its condition.
    var waitReasons: [UUID: String] = [:]
    var paneGoals: [PaneID: String] = [:]
    var continueBanner = false
    /// The terminal where the user runs the work of an agent.
    var tryPanes: [PaneID: PaneID] = [:]
    private var tick: Timer?
    var allowLock = AllowLock()
    struct ShownRequest: Equatable {
        var row: String?
        var page = DeskPage.conversation
        var request: UUID?
    }
    var lastShown = ShownRequest()
    /// The user just chose this row or page.
    var userMoved = false
    private var healthTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    var onHealthNote: ((PaneID, String) -> Void)?

    private let taskPath: URL

    /// Tests pass a file in a temporary folder.
    init(workspace: WorkspaceController, requests: RequestController, taskPath: URL = TaskFile.defaultPath()) {
        self.workspace = workspace
        self.taskPath = taskPath
        self.requests = requests
        host.isHidden = true
        host.show(model: model, actions: makeActions(), reviewBox: reviewBox, terminalBox: terminalBox, browserBox: browserBox)
        let previous = requests.onChange
        requests.onChange = { [weak self] in
            previous?()
            self?.reload()
        }
        requests.onAnswered = { [weak self] pane in self?.noteAnswered(pane) }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.woke() }
        }
        loadTasks()
        startHealthTimer()
    }

    deinit {
        tick?.invalidate()
        healthTimer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    func attach(to content: NSView, below tabStrip: NSView) {
        host.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            host.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            host.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    func setVisible(_ visible: Bool) {
        if visible, host.isHidden {
            model.timesShown += 1
            workspace.readClosedProjects()
        }
        host.isHidden = !visible
        if visible {
            startTick()
            reload()
        } else {
            tick?.invalidate()
            tick = nil
            model.pointerOverList = false
            model.showsTryIt = false
            followedPane = nil
            shownTerminal = nil
        }
    }

    func handle(pane: PaneID, event: HookEvent) {
        let worktree = workspace.gitMonitor?.snapshot(for: pane)?.worktreePath
        activity.apply(pane: pane, event: event, at: Date(), worktree: worktree)
        var rule = health[pane] ?? HealthRule()
        applyHealth(&rule, event: event, at: Date())
        health[pane] = rule
        checkHealth(now: Date())
        reload()
    }

    func paneClosed(_ pane: PaneID) {
        activity.remove(pane: pane)
        health[pane] = nil
        if let task = tasks.tasks.first(where: { $0.pane == pane }),
           task.state == .running || task.state == .starting {
            tasks.markStopped(
                task.id, reason: workspace.isQuitting ? TaskFile.restartStopReason : "Stopped when the tab closed"
            )
            saveTasks()
        }
        paneGoals[pane] = nil
        tryPanes[pane] = nil
        reload()
    }

    func reload() {
        guard workspace.dashboardVisible || !host.isHidden else { return }
        workspace.dropFailedStarts()
        model.allowLocked = allowLock.isLocked(at: Date())
        model.showsBrowser = workspace.browserSettings.isOn
        let built = DashboardModel(
            agents: agents(), tasks: waitingTasks(), worktrees: worktreesWithoutAgent(),
            tabOrder: workspace.model.tabs, grouping: grouping
        )
        model.grouping = grouping
        model.empty = built.isEmpty
        model.continueBanner = continueBanner
        model.continueCount = tasks.waiting.count
        model.summary = DashboardSummary(
            needsYouCount: built.sections.first { $0.title == DashboardModel.needsYouTitle }?.rows.count ?? 0,
            working: built.sections.first { $0.title == DashboardModel.workingTitle }?.rows.count ?? 0,
            waiting: tasks.waiting.count,
            finished: built.sections.first { $0.title == DashboardModel.finishedTitle }?.rows.count ?? 0
        )
        if grouping != .status {
            model.summary.needsYouCount = agents().filter {
                $0.status == .waitingPermission || $0.status == .askingQuestion || $0.status == .failed
            }.count
            model.summary.working = agents().filter { $0.status == .working }.count
            model.summary.finished = agents().filter {
                DashboardModel.isFinished(status: $0.status, turnsCompleted: $0.turnsCompleted)
            }.count
        }
        // Rows never jump under the mouse. What they say is always current.
        let keepsOrder = model.pointerOverList && shown?.grouping == grouping
        let sections = keepsOrder ? built.sections(inOrderOf: shown?.sections ?? []) : built.sections
        shown = built
        shown?.sections = sections
        chooseRow(in: sections.flatMap(\.rows))
        model.sections = sections.map { section in
            DashboardSection(
                id: section.id, title: section.title,
                countText: section.finishedLine ?? section.countText,
                rows: section.rows.map { row in viewRow(row, selected: row.id == selectedID) }
            )
        }
        model.limits = workspace.accountLimits()
        fillDetail()
        model.objectWillChange.send()
        if followedPane != workspace.gitPane {
            followedPane = workspace.gitPane
            workspace.refreshGit()
        }
        showTerminal()
        workspace.placeBrowser()
    }

    /// The running terminal itself moves here. Its tab takes it back when that is shown.
    private func showTerminal() {
        guard workspace.dashboardVisible else { return }
        let session = model.shownPage == .conversation ? selectedPane().flatMap { workspace.sessions[$0] } : nil
        terminalBox.take(session?.terminalView)
        guard session?.paneID != shownTerminal else { return }
        shownTerminal = session?.paneID
        workspace.noteLookedAt()
    }

    private func chooseRow(in rows: [DashboardModel.Row]) {
        let here = rows.filter { $0.worktree != nil && $0.worktree == selectedWorktree }
        let row = rows.first { $0.id == selectedID }
            // First what is left of the stopped agent, because others can work in the same folder.
            ?? here.first { $0.pane == nil } ?? here.first
            ?? rows.first
        selectedID = row?.id
        selectedWorktree = row?.worktree
    }

    func selectedPane() -> PaneID? {
        model.selectedRow?.pane.map(PaneID.init(rawValue:))
    }

    /// A tab in a worktree without an agent.
    func worktreeTab(_ row: DashboardRow) -> PaneID? {
        guard row.pane == nil else { return nil }
        return row.worktree.flatMap { workspace.gitMonitor?.panes(in: $0).first }
    }

    /// The tab through which Git answers for the chosen row.
    var gitPane: PaneID? {
        selectedPane() ?? model.selectedRow?.worktree.flatMap { workspace.gitMonitor?.paneNear($0) }
    }

    func openSelectedTab() {
        if let pane = selectedPane() ?? model.selectedRow.flatMap(worktreeTab), workspace.sessions[pane] != nil {
            workspace.openPane(pane)
        }
    }

    /// Being quiet sends no event, so a clock has to look. It also runs while the dashboard is closed.
    private func startHealthTimer() {
        healthTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkHealth(now: Date()) }
        }
    }

    private func startTick() {
        tick?.invalidate()
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
    }

    func loadTasks() {
        let file = TaskFile(path: taskPath, now: Date())
        let loaded = file.load()
        tasks = loaded.list
        continueBanner = !tasks.waiting.isEmpty && !tasks.continueAfterRestart
        if continueBanner {
            workspace.showGitNotice("\(tasks.waiting.count) tasks are waiting. Use Continue on the Agents page.")
        }
        if let report = loaded.report {
            workspace.showGitNotice(reportText(report))
        }
    }

    func saveTasks() {
        do {
            try TaskFile(path: taskPath, now: Date()).save(tasks)
        } catch {
            workspace.showGitNotice("The tasks could not be saved.")
        }
    }

    private func reportText(_ report: TaskFileReport) -> String {
        switch report.kind {
        case .broken: return "The task file was broken and was kept under another name."
        case .newerVersion: return "The task file is from a newer version. It was kept under another name."
        case .skippedTasks(let count): return "\(count) unreadable task\(count == 1 ? "" : "s") skipped."
        }
    }
}
