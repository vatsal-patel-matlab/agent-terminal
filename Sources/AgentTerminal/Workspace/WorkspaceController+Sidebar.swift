import AgentCore
import AppKit

/// The sidebar with projects, tasks and panes, and compact mode.
extension WorkspaceController {
    func toggleSidebar() { settings.update { $0.showsSidebar.toggle() } }

    func toggleCompact() { settings.update { $0.compact.toggle() } }

    func applySidebar(from old: AppSettings, to new: AppSettings) {
        if old.compact != new.compact { applyDensity() }
        if old.showsSidebar != new.showsSidebar || old.sidebarWidth != new.sidebarWidth { layoutGitPanel() }
    }

    func applyDensity() {
        Density.current = settings.settings.compact ? .compact : .normal
        layoutTabStrip()
        tabStrip.needsLayout = true
        paneLayout.applyDensity()
        gitPanelGaps.forEach { $0.constant = Theme.paneGap }
        sidebar.applyDensity()
        dashboard?.model.density = Density.current
        layoutGitPanel()
    }

    func attachSidebar(to content: NSView) {
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(sidebar)
        let width = sidebar.widthAnchor.constraint(equalToConstant: settings.settings.sidebarWidth)
        let leading = paneLayout.leadingAnchor.constraint(equalTo: content.leadingAnchor)
        let strip = tabStrip.heightAnchor.constraint(equalToConstant: TabStripView.height)
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            sidebar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            width, leading, strip,
        ])
        sidebarWidthConstraint = width
        paneLayoutLeading = leading
        tabStripHeight = strip
        sidebar.actions = makeSidebarActions()
        sidebar.resizeEdge.onDrag = { [weak self] x in
            self?.sidebarDragWidth = Double(x).limited(to: AppSettings.sidebarWidths)
            self?.layoutGitPanel()
        }
        sidebar.resizeEdge.onDragEnd = { [weak self] in
            guard let self, sidebarDragWidth != nil, let shown = sidebarWidthConstraint?.constant else { return }
            sidebarDragWidth = nil
            settings.update { $0.sidebarWidth = Double(shown) }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidResize), name: NSWindow.didResizeNotification, object: window
        )
    }

    /// A narrow window has less room for the panels.
    @objc private func windowDidResize(_ notification: Notification) {
        if settings.settings.showsSidebar || gitPanelVisible { layoutGitPanel() }
    }

    /// Part of `layoutGitPanel`, because both panels share the room beside the terminals.
    func layoutSidebar() -> PanelWidths {
        let wanted = settings.settings
        let isOn = wanted.showsSidebar && !isZenMode
        let widths = PanelWidths(
            window: window?.contentView.map { Double($0.bounds.width) } ?? .infinity,
            sidebar: isOn ? sidebarDragWidth ?? wanted.sidebarWidth : 0,
            gitPanel: gitPanelVisible && !isZenMode ? gitPanelWidth : 0, minGitPanel: Self.gitPanelMinWidth
        )
        let isShown = widths.sidebar > 0
        if isShown { sidebarWidthConstraint?.constant = widths.sidebar }
        paneLayoutLeading?.constant = widths.sidebar
        gitPanelFillConstraint?.constant = widths.sidebar + Theme.paneGap
        let hides = !isShown || dashboardVisible
        // A hidden view would keep the keys or give them to any other view.
        if hides, sidebar.hasKeyboard { focusedSession()?.focus() }
        if sidebar.isHidden != hides {
            sidebar.isHidden = hides
            refreshSidebar()
        }
        return widths
    }

    /// Past the leftmost pane comes the sidebar, and from there right goes back.
    func moveFocusThroughSidebar(_ direction: FocusDirection) -> Bool {
        if sidebar.hasKeyboard {
            if direction == .right { focusedSession()?.focus() }
            return true
        }
        guard direction == .left, !sidebar.isHidden else { return false }
        var next = model
        next.moveFocus(direction: direction)
        guard next.focusedPane == model.focusedPane else { return false }
        sidebar.takeKeyboard()
        return true
    }

    // MARK: Content

    func refreshSidebar() {
        guard !sidebar.isHidden else { return }
        sidebar.show(sidebarModel(), focused: model.focusedPane)
    }

    func sidebarModel() -> SidebarModel {
        let known = knownProjectFolders
        return SidebarModel(panes: model.tabs.map { pane in
            let git = gitMonitor?.snapshot(for: pane)
            let project = projectFolder(of: pane)
            return SidebarPane(
                pane: pane, title: model.title(of: pane), project: project,
                projectName: ProjectName.shown(project, among: known), goal: goal(of: pane),
                worktree: git.flatMap { $0.worktreePath == project ? nil : $0.worktreePath },
                worktreeName: GitBarText.displayBranch(git?.status.branch)
            )
        })
    }

    /// For several panes: the one that needs you most, and all their queued prompts.
    private func sidebarLook(of panes: [PaneID]) -> SidebarLook? {
        let agents = AgentOverview(store.summaries.filter { panes.contains($0.pane) }).rows
        guard let pane = agents.first?.pane ?? panes.first(where: isStarting) ?? panes.first else { return nil }
        let status = store.status(of: pane), queues = panes.map(queue.queue)
        return SidebarLook(
            status: status, state: status.displayText ?? (isStarting(pane) ? "Starting" : "Terminal"),
            time: status == .noAgent ? "" : timeInStatus(of: pane),
            queueCount: queues.reduce(0) { $0 + $1.items.count },
            queuePaused: queues.contains { !$0.items.isEmpty && $0.isPaused }
        )
    }

    func timeInStatus(of pane: PaneID) -> String {
        guard let since = store.statusSince(of: pane) else { return "" }
        let seconds = max(0, Int(Date().timeIntervalSince(since)))
        if seconds < 60 { return "\(seconds)s" }
        return seconds < 3600 ? "\(seconds / 60)m" : "\(seconds / 3600)h"
    }

    private func makeSidebarActions() -> SidebarActions {
        SidebarActions(
            lookOf: { [weak self] in self?.sidebarLook(of: $0) },
            open: { [weak self] in self?.focusPane($0); self?.focusTerminal() },
            rename: { [weak self] in self?.askForName(of: $0) },
            setGoal: { [weak self] in self?.askForGoal(of: $0) },
            close: { [weak self] in self?.closeTab($0) },
            canMove: { [weak self] in self?.movedInSidebar($0, toGap: $1, in: $2) != nil },
            move: { [weak self] pane, gap, parent in
                guard let self, let moved = movedInSidebar(pane, toGap: gap, in: parent) else { return }
                model = moved
                refreshAfterUserFocus()
            },
            leave: { [weak self] in self?.focusedSession()?.focus() },
            refresh: { [weak self] in self?.refreshSidebar() }
        )
    }

    private func movedInSidebar(_ pane: PaneID, toGap gap: Int, in parent: SidebarModel.ID) -> WorkspaceModel? {
        sidebarModel().moving(pane, toGap: gap, in: parent, of: model)
    }

    private func askForName(of pane: PaneID) {
        guard let title = TabButton.askForTitle(instead: model.title(of: pane)) else { return }
        tabStripView(tabStrip, didRename: pane, title: title)
    }

    private func askForGoal(of pane: PaneID) {
        tabStripView(tabStrip, didRequestGoal: pane)
    }
}
