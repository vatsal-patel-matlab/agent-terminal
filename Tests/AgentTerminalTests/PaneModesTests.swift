import AgentCore
import AppKit
import Testing
@testable import AgentTerminal

/// Never on screen, and its full screen is only pretended.
private final class FullScreenWindow: NSWindow {
    var isFull = false
    var switches = 0

    override var styleMask: NSWindow.StyleMask {
        get { isFull ? super.styleMask.union(.fullScreen) : super.styleMask }
        set { super.styleMask = newValue }
    }

    override func toggleFullScreen(_ sender: Any?) { switches += 1 }

    func finishSwitch() {
        begin(toFullScreen: !isFull)
        end()
    }

    func begin(toFullScreen: Bool) {
        post(toFullScreen ? NSWindow.willEnterFullScreenNotification : NSWindow.willExitFullScreenNotification)
        isFull = toFullScreen
    }

    func end() { post(isFull ? NSWindow.didEnterFullScreenNotification : NSWindow.didExitFullScreenNotification) }

    private func post(_ name: Notification.Name) { NotificationCenter.default.post(name: name, object: self) }
}

@MainActor
private final class Practice {
    let store = AgentStore()
    let workspace: WorkspaceController
    let window = FullScreenWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled, .resizable],
        backing: .buffered, defer: true
    )
    private(set) var panes: [PaneID] = []

    /// One tab, and a group of three panes in front. No shell runs.
    init() throws {
        workspace = try PracticeHome.workspace(store: store)
        workspace.attach(to: window)
        let tree = try #require(LayoutPreset.large.tree(folder: "/").opened()).group
        panes = tree.paneIDs()
        for pane in workspace.model.tabs + panes { addSession(pane) }
        workspace.model.addGroup(tree)
        refresh()
    }

    func addSession(_ pane: PaneID) {
        workspace.sessions[pane] = TerminalPaneSession(paneID: pane, startDirectory: "/", socketPath: nil)
        store.add(pane: pane)
    }

    func refresh() {
        workspace.refreshAfterUserFocus()
        layOut()
    }

    func layOut() { window.contentView?.layoutSubtreeIfNeeded() }

    func size(_ pane: PaneID) -> NSSize { workspace.sessions[pane]?.terminalView.frame.size ?? .zero }
    func isShown(_ pane: PaneID) -> Bool { workspace.sessions[pane]?.terminalView.window != nil }

    func ask(_ pane: PaneID) throws {
        let requests = RequestController(store: store, isOnScreen: { [workspace] in workspace.isInFront($0) })
        for body in [
            ["session_id": "a", "hook_event_name": "UserPromptSubmit"],
            ["session_id": "a", "hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": ["command": "ls"]],
        ] as [[String: Any]] {
            _ = requests.handle(
                paneIDText: pane.rawValue.uuidString, body: try JSONSerialization.data(withJSONObject: body),
                canAnswer: false, reply: HookReply { _ in }
            )
        }
        workspace.refreshUI()
    }
}

@MainActor
@Test func focusModeComesBackWithTheSameSizes() throws {
    let practice = try Practice()
    let workspace = practice.workspace, panes = practice.panes
    let tree = workspace.model.selectedGroup, sizes = panes.map(practice.size)
    #expect(sizes.allSatisfy { $0.width > 100 && $0.height > 100 })
    workspace.toggleFocusMode()
    practice.layOut()
    #expect(panes.map(practice.isShown) == [true, false, false])
    #expect(practice.size(panes[0]).width > 900)
    // A hidden pane counts as not seen, so its alerts come.
    #expect(panes.map(workspace.isInFront) == [true, false, false])
    #expect(Array(panes.dropFirst()).map(practice.size) == Array(sizes.dropFirst()))

    workspace.moveFocus(direction: .right)
    practice.layOut()
    #expect(panes.map(practice.isShown).filter { $0 }.count == 1)
    #expect(practice.isShown(workspace.model.focusedPane))
    #expect(workspace.model.focusedPane != panes[0])

    workspace.toggleFocusMode()
    practice.layOut()
    #expect(workspace.model.selectedGroup.root == tree.root)
    #expect(panes.map(practice.size) == sizes)
}

/// Each size reaches the shell as a signal, so a change must set the last size at once.
@MainActor
@Test func eachChangeGivesATerminalOneSize() throws {
    let practice = try Practice()
    let view = try #require(practice.workspace.sessions[practice.panes[0]]?.terminalView)
    var widths: [Int] = []
    view.postsFrameChangedNotifications = true
    let token = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: nil) { _ in
        MainActor.assumeIsolated { widths.append(Int(view.frame.width)) }
    }
    defer { NotificationCenter.default.removeObserver(token) }
    practice.workspace.toggleFocusMode()
    practice.layOut()
    #expect(Set(widths).count == 1)
    widths = []
    practice.workspace.toggleFocusMode()
    practice.layOut()
    #expect(Set(widths).count == 1)
}

@MainActor
@Test func panesFadeOnlyWhenTheUserWantsMotion() throws {
    let practice = try Practice()
    let host = try #require(practice.workspace.paneLayout.subviews.first)
    host.layer?.removeAllAnimations()
    practice.workspace.settings.update { $0.animates = false }
    practice.workspace.toggleFocusMode()
    #expect(host.layer?.animationKeys() == nil)
    practice.workspace.settings.update { $0.animates = true }
    practice.workspace.toggleFocusMode()
    #expect((host.layer?.animationKeys() != nil) == Motion.isAllowed)
}

@MainActor
@Test func focusModeNeedsMoreThanOnePane() throws {
    let practice = try Practice()
    practice.workspace.focusPane(practice.workspace.model.tabs[0])
    practice.workspace.toggleFocusMode()
    #expect(!practice.workspace.isFocusMode)
}

@MainActor
@Test func zenShowsOneTerminalAndComesBack() throws {
    let practice = try Practice()
    let workspace = practice.workspace, panes = practice.panes
    workspace.showGitPanel(page: .worktrees)
    practice.layOut()
    let sizes = panes.map(practice.size)

    workspace.toggleZenMode()
    practice.layOut()
    #expect(practice.window.switches == 1)
    #expect(workspace.tabStrip.isHidden)
    #expect(workspace.gitPanel.isHidden)
    #expect(panes.map(practice.isShown) == [true, false, false])
    #expect(practice.size(panes[0]).width > 900)
    #expect(!workspace.gitBarState(for: panes[0]).visible)
    practice.window.finishSwitch()

    // The green button of macOS.
    practice.window.finishSwitch()
    practice.layOut()
    #expect(!workspace.isZenMode)
    #expect(practice.window.switches == 1)
    #expect(!workspace.tabStrip.isHidden)
    #expect(!workspace.gitPanel.isHidden)
    #expect(panes.map(practice.size) == sizes)
}

@MainActor
@Test func zenTellsWhenAnotherAgentWaits() throws {
    let practice = try Practice()
    let workspace = practice.workspace
    workspace.toggleZenMode()
    #expect(workspace.zenNotice.isHidden)
    try practice.ask(practice.panes[0])
    #expect(workspace.zenNotice.isHidden)
    try practice.ask(practice.panes[1])
    #expect(!workspace.zenNotice.isHidden)
    workspace.zenNotice.onPress()
    #expect(workspace.model.focusedPane == practice.panes[1])
    #expect(workspace.isZenMode)
    workspace.toggleZenMode()
    #expect(workspace.zenNotice.isHidden)
}

@MainActor
@Test func zenReturnsToTheAgentsPage() throws {
    let practice = try Practice()
    let workspace = practice.workspace
    workspace.toggleDashboard()
    workspace.toggleZenMode()
    #expect(!workspace.dashboardVisible)
    #expect(!workspace.paneLayout.isHidden)
    workspace.toggleZenMode()
    #expect(workspace.dashboardVisible)
    #expect(workspace.dashboardReturnPane == practice.panes[0])
}

@MainActor
@Test func openingTheAgentsPageLeavesZen() throws {
    let practice = try Practice()
    practice.workspace.toggleZenMode()
    practice.workspace.toggleDashboard()
    #expect(!practice.workspace.isZenMode)
    #expect(practice.workspace.dashboardVisible)
}
