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
        let hookServer = HookServer(store: store)
        hookServer.start()
        self.hookServer = hookServer

        let workspace = WorkspaceController(store: store, socketPath: hookServer.socketPath)
        self.workspace = workspace
        workspace.attach(to: window)
        connectAlerts(store: store, workspace: workspace)

        let claudeConnection = ClaudeConnection()
        self.claudeConnection = claudeConnection
        claudeConnection.onConnected = { Task { await AlertPermission.askIfUndecided() } }
        claudeConnection.checkAtStart()
        let menuTarget = AppMenuTarget(workspace: workspace, claudeConnection: claudeConnection)
        self.menuTarget = menuTarget
        AppMenu.install(workspace: workspace, menuTarget: menuTarget)

        workspace.bootstrapIfNeeded()
    }

    @MainActor
    private func connectAlerts(store: AgentStore, workspace: WorkspaceController) {
        let place: (PaneID) -> String = { [weak workspace] in workspace?.place(of: $0) ?? "" }
        let open: (PaneID?) -> Void = { [weak self] in self?.openPane($0) }
        let alerts = AlertController(
            isOnScreen: { [weak workspace] in workspace?.isOnScreen($0) ?? false }, placeOf: place, onOpen: open
        )
        let menuBarItem = MenuBarItem(store: store, placeOf: place, onOpen: open)
        store.onChange = { [weak workspace, weak alerts, weak menuBarItem] change in
            workspace?.refreshUI()
            alerts?.handle(change)
            menuBarItem?.refresh()
        }
        workspace.onLookedAt = { [weak alerts] in alerts?.remove($0) }
        self.alerts = alerts
        self.menuBarItem = menuBarItem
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
        alerts?.removeAll()
        hookServer?.stop()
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
        if workspace.anyRunningCommand() {
            if CloseConfirmation.confirmClose(message: "Quit Agent Terminal?") {
                workspace.terminateAll()
                return .terminateNow
            }
            return .terminateCancel
        }
        workspace.terminateAll()
        return .terminateNow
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