import AgentCore
import AppKit

@objcMembers
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindow: NSWindow?
    private var workspace: WorkspaceController?
    private var menuTarget: AppMenuTarget?
    private var hookServer: HookServer?
    private var claudeConnection: ClaudeConnection?
    private var alerts: AlertController?
    private var menuBarItem: MenuBarItem?
    private var requests: RequestController?
    private var inbox: InboxPanel?
    private var store: AgentStore?
    private var phoneSessions: PhoneSessions?
    private var phoneAccess: PhoneAccess?
    private var phoneWindow: PhoneAccessWindow?
    private var updates: UpdateController?
    private var updatePopover: UpdatePopover?
    private var pendingChange: StatusChange?
    private var handlingHook = false
    /// Folders that arrived before the window was ready.
    private var waitingFolders: [String] = []
    private var isReady = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.info("app started")

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Agent Terminal"
        window.minSize = NSSize(width: 720, height: 440)
        window.isReleasedWhenClosed = false
        window.backgroundColor = Theme.window
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovable = true
        window.isMovableByWindowBackground = false
        window.delegate = self
        window.center()
        mainWindow = window
        showMainWindow()

        let store = AgentStore()
        self.store = store
        let hookServer = HookServer()
        hookServer.start()
        self.hookServer = hookServer

        let workspace = WorkspaceController(store: store, socketPath: hookServer.socketPath)
        self.workspace = workspace
        workspace.attach(to: window)
        let monitor = RepositoryMonitor(runner: .shared, store: store, panes: workspace)
        workspace.attachGitMonitor(monitor)
        connectInbox(store: store, workspace: workspace, hookServer: hookServer)
        if let requests {
            workspace.attachDashboard(requests: requests)
            connectPhone(requests: requests, store: store, workspace: workspace)
        }
        workspace.onHealthNote = { [weak alerts] pane, text in
            alerts?.showHealth(pane: pane, text: text)
        }

        let claudeConnection = ClaudeConnection()
        self.claudeConnection = claudeConnection
        workspace.isClaudeConnected = { [weak claudeConnection] in claudeConnection?.isConnected == true }
        claudeConnection.onConnected = {
            Task { await AlertPermission.askIfUndecided() }
        }
        claudeConnection.checkAtStart()
        let updates = UpdateController.live()
        let updatePopover = UpdatePopover(
            updates: updates, button: workspace.tabStrip.updateButton,
            workingAgents: { [weak store] in store?.summaries.filter { $0.status == .working }.count ?? 0 }
        )
        self.updates = updates
        self.updatePopover = updatePopover
        updates.start()
        guard let inbox, let phoneWindow else { return }
        let menuTarget = AppMenuTarget(
            workspace: workspace, claudeConnection: claudeConnection, inbox: inbox, phoneWindow: phoneWindow,
            updatePopover: updatePopover
        )
        self.menuTarget = menuTarget
        AppMenu.install(menuTarget: menuTarget)

        workspace.bootstrapIfNeeded(folders: waitingFolders)
        waitingFolders = []
        isReady = true
    }

    /// `agent-terminal FOLDER`, or a folder dropped on the Dock icon. At the start, macOS calls this before the window exists.
    func application(_ application: NSApplication, open urls: [URL]) {
        let folders = urls.filter { $0.isFileURL && $0.hasDirectoryPath }.map(\.path)
        guard isReady, let workspace else {
            waitingFolders += folders
            return
        }
        folders.forEach { workspace.newTab(in: $0) }
        showMainWindow()
    }

    @MainActor
    private func connectPhone(requests: RequestController, store: AgentStore, workspace: WorkspaceController) {
        let sessions = PhoneSessions(workspace: workspace, requests: requests, store: store)
        let access = PhoneAccess(sessions: sessions)
        requests.isAway = { [weak sessions, weak access] pane in
            sessions?.isPhonePane(pane) == true && access?.isAway == true
        }
        // The user is back at the Mac, so Claude asks in the tab that is on screen.
        access.onReturned = { [weak workspace] in workspace?.noteWindowSeen() }
        access.onChange = { [weak self, weak access] in self?.menuBarItem?.showPhone(access?.isOn == true) }
        phoneSessions = sessions
        phoneAccess = access
        phoneWindow = PhoneAccessWindow(access: access, sessions: sessions)
    }

    @MainActor
    private func connectInbox(store: AgentStore, workspace: WorkspaceController, hookServer: HookServer) {
        let place: (PaneID) -> String = { [weak workspace] in workspace?.place(of: $0) ?? "" }
        let open: (PaneID?) -> Void = { [weak self] in self?.openPane($0) }
        let requests = RequestController(
            store: store, isOnScreen: { [weak workspace] in workspace?.isOnScreen($0) ?? false }
        )
        let inbox = InboxPanel(
            requests: requests, store: store, placeOf: place,
            folderOf: { [weak workspace] in workspace?.folder(of: $0) ?? "" },
            onOpen: { [weak self] pane in self?.openPane(pane) }
        )
        let alerts = AlertController(
            isOnScreen: { [weak workspace] in workspace?.isOnScreen($0) ?? false },
            placeOf: place,
            heldOf: { [weak requests] in requests?.oldest(in: $0) },
            onOpen: open,
            onReview: { [weak self] id in self?.review(id) },
            onAnswer: { [weak self] id, decision in
                self?.answerFromAlert(id, decision) ?? .noLongerWaiting
            },
            onReply: { [weak workspace] pane, text in workspace?.sendPrompt(text, to: pane) }
        )
        let menuBarItem = MenuBarItem(
            store: store, placeOf: place, onOpen: open, onInbox: { [weak inbox] in inbox?.toggle() }
        )
        store.onChange = { [weak self, weak workspace, weak menuBarItem, weak alerts] change in
            self?.pendingChange = change
            workspace?.refreshUI()
            menuBarItem?.refresh()
            if self?.handlingHook != true {
                alerts?.handle(change)
            }
        }
        workspace.onLookedAt = { [weak alerts, weak requests] panes in
            requests?.release(panes)
            alerts?.remove(panes)
        }
        workspace.queue.onChange = { [weak workspace] in
            workspace?.refreshUI()
            workspace?.dashboard?.reload()
        }
        workspace.queue.onPaused = { [weak workspace, weak alerts, weak store] pane, reason in
            guard let workspace, let store else { return }
            if QueueAlert.showsPausedAlert(
                reason: reason, status: store.status(of: pane), isOnScreen: workspace.isOnScreen(pane)
            ) {
                alerts?.showQueuePaused(pane: pane, reason: reason)
            }
        }
        workspace.onPaneClosed = { [weak self, weak requests, weak workspace] pane in
            requests?.paneClosed(pane)
            self?.phoneSessions?.paneClosed(pane)
            workspace?.queue.paneClosed(pane)
        }
        hookServer.onRequest = { [weak self, weak requests, weak alerts, weak store, weak workspace] paneID, body, canAnswer, mark, reply in
            let isDenied = mark?.isGuard == true
                && self?.answerGuard(pane: PaneID(uuidString: paneID), mark: mark, body: body, reply: reply) == true
            self?.pendingChange = nil
            self?.handlingHook = true
            let event = requests?.handle(paneIDText: paneID, body: body, canAnswer: canAnswer, reply: reply)
            if let pane = PaneID(uuidString: paneID), let event {
                self?.phoneSessions?.note(pane: pane, event: event, mark: mark)
                // A denied tool call never runs, so it must not show up as a step.
                if !isDenied { workspace?.handleHook(pane: pane, event: event) }
            }
            self?.handlingHook = false
            if let change = self?.pendingChange {
                if change.to == .done, workspace?.queue.holdsDoneAlert(for: change.pane) == true {
                    Log.alerts.debug("alert skipped pane=\(change.pane, privacy: .public) reason=queue may send")
                } else {
                    alerts?.handle(change)
                }
            } else if let pane = PaneID(uuidString: paneID), let store, requests?.oldest(in: pane) != nil {
                alerts?.showNext(in: pane, status: store.status(of: pane), text: nil)
            }
        }
        self.requests = requests
        self.inbox = inbox
        self.alerts = alerts
        self.menuBarItem = menuBarItem
    }

    /// Without a phone session that knows this tool call, the answer is no. True when it was no.
    @MainActor
    private func answerGuard(pane: PaneID?, mark: PhoneHookMark?, body: Data, reply: HookReply) -> Bool {
        let answer = mark.flatMap { phoneSessions?.handleGuard(pane: pane, mark: $0, body: body) }
            ?? PhoneGuard.reply("Agent Terminal does not know this phone session.")
        reply.send(answer)
        return !answer.isEmpty
    }

    @MainActor
    private func review(_ id: HeldRequest.ID) {
        let pane = requests?.request(id)?.pane
        showMainWindow()
        workspace?.noteWindowSeen()
        if requests?.request(id) != nil {
            inbox?.show(selecting: id)
        } else if let pane {
            openPane(pane)
        }
    }

    @MainActor
    private func answerFromAlert(_ id: HeldRequest.ID, _ decision: RequestController.Decision) -> RequestController.AnswerResult {
        let pane = requests?.request(id)?.pane
        let result = requests?.answer(id, decision) ?? .noLongerWaiting
        if result == .noLongerWaiting {
            openPane(pane)
        } else if let pane, workspace?.isOnScreen(pane) == false, let store {
            alerts?.showNext(in: pane, status: store.status(of: pane), text: nil)
        }
        return result
    }

    /// The one way to a pane from outside the window: notifications and the menu bar.
    @MainActor
    private func openPane(_ pane: PaneID?) {
        if let pane {
            workspace?.openPane(pane)
        }
        showMainWindow()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        showMainWindow()
        workspace?.noteWindowSeen()
    }

    func applicationWillTerminate(_ notification: Notification) {
        phoneAccess?.turnOff()
        phoneSessions?.quit()
        requests?.releaseAll()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        alerts?.removeAll()
        hookServer?.stop()
        updates?.appWillClose()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        workspace?.bootstrapIfNeeded()
        return true
    }

    private func showMainWindow() {
        guard let window = mainWindow else {
            Log.app.fault("show main window failed: no window")
            return
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.level = .normal
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        Log.app.info("main window shown frame=\(NSStringFromRect(window.frame), privacy: .public)")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let workspace else { return .terminateNow }
        if workspace.confirmQuit() {
            workspace.terminateAll()
            return .terminateNow
        }
        return .terminateCancel
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Quitting asks once if something is running.
        NSApp.terminate(nil)
        return false
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        workspace?.noteWindowSeen()
    }
}