import AgentCore
import AppKit
import Testing
@testable import AgentTerminal

/// The workspace in a window that is never shown, without shells.
@MainActor
final class PracticeWindow {
    let store = AgentStore()
    let workspace: WorkspaceController
    let window: NSWindow
    private let taskFolder = FileManager.default.temporaryDirectory.appendingPathComponent("agent-sidebar-\(UUID().uuidString)")

    init(width: CGFloat = 1100) throws {
        workspace = try PracticeHome.workspace(store: store)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 600),
            styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Theme.window
        workspace.attach(to: window)
        workspace.dashboard = DashboardController(
            workspace: workspace, requests: RequestController(store: store, isOnScreen: { _ in false }),
            taskPath: taskFolder.appendingPathComponent(TaskFile.fileName)
        )
    }

    deinit { try? FileManager.default.removeItem(at: taskFolder) }

    func addTab(_ title: String, goal: String? = nil, event: String? = nil) throws -> PaneID {
        let pane = PaneID()
        workspace.model.addTab(pane, focused: false)
        workspace.model.rename(pane, to: title)
        store.add(pane: pane)
        if let goal { workspace.setGoal(goal, for: pane) }
        if let event {
            let body = try JSONSerialization.data(withJSONObject: [
                "session_id": title, "hook_event_name": event, "prompt": "x", "tool_name": "Bash", "tool_input": ["command": "ls"],
            ])
            store.handleHook(paneIDText: pane.rawValue.uuidString, body: body)
        }
        return pane
    }

    func layOut() {
        workspace.refreshAfterUserFocus()
        window.contentView?.layoutSubtreeIfNeeded()
    }

    var titles: [String] {
        let outline = workspace.sidebar.outline
        return (0 ..< outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? SidebarItem)?.node.title }
    }

    func press(_ key: UInt16, _ characters: String) throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: key
        ))
        workspace.sidebar.outline.keyDown(with: event)
    }
}

@Suite(.serialized) @MainActor
struct SidebarTests {
    private static let left: (UInt16, String) = (123, "\u{F702}"), right: (UInt16, String) = (124, "\u{F703}")
    private static let down: (UInt16, String) = (125, "\u{F701}"), enter: (UInt16, String) = (36, "\r")

    @Test func sidebarTakesItsRoomFromTheTerminals() throws {
        let practice = try PracticeWindow()
        let workspace = practice.workspace
        practice.layOut()
        #expect(workspace.sidebar.isHidden)
        #expect(workspace.paneLayout.frame.width == 1100)

        workspace.toggleSidebar()
        practice.layOut()
        #expect(workspace.sidebar.frame.width == 230)
        #expect(workspace.paneLayout.frame.minX == 230)

        workspace.dashboardVisible = true
        practice.layOut()
        #expect(workspace.sidebar.isHidden)
        workspace.dashboardVisible = false

        workspace.gitPanelVisible = true
        workspace.gitPanelFillsWindow = true
        practice.layOut()
        #expect(workspace.gitPanel.frame.minX == 230 + Theme.paneGap)
        #expect(workspace.paneLayout.frame.width >= PanelWidths.minTerminals)

        workspace.gitPanelFillsWindow = false
        practice.window.setContentSize(NSSize(width: 720, height: 440))
        practice.layOut()
        #expect(workspace.sidebar.isHidden)
        #expect(workspace.paneLayout.frame.width >= PanelWidths.minTerminals)
    }

    @Test func draggingTheEdgeSavesTheWidthAtTheEnd() throws {
        let practice = try PracticeWindow()
        let workspace = practice.workspace
        workspace.toggleSidebar()
        workspace.sidebar.resizeEdge.onDrag?(300)
        practice.layOut()
        #expect(workspace.sidebar.frame.width == 300)
        #expect(workspace.settings.settings.sidebarWidth == 230)
        workspace.sidebar.resizeEdge.onDragEnd?()
        #expect(workspace.settings.settings.sidebarWidth == 300)
        workspace.sidebar.resizeEdge.onDrag?(20)
        workspace.sidebar.resizeEdge.onDragEnd?()
        #expect(workspace.settings.settings.sidebarWidth == AppSettings.sidebarWidths.lowerBound)
    }

    @Test func sidebarWorksFromTheKeyboard() throws {
        let practice = try PracticeWindow()
        let workspace = practice.workspace
        workspace.model.rename(workspace.model.focusedPane, to: "shell")
        let api = try practice.addTab("api", goal: "Launch", event: "UserPromptSubmit")
        workspace.toggleSidebar()
        practice.layOut()
        let project = DashboardModel.noProjectTitle
        #expect(practice.titles == [project, "shell", "Launch", "api"])

        workspace.moveFocus(direction: .left)
        #expect(workspace.sidebar.hasKeyboard)
        #expect(workspace.sidebar.outline.selectedRow == 1)
        try practice.press(Self.down.0, Self.down.1)
        try practice.press(Self.left.0, Self.left.1)
        #expect(practice.titles == [project, "shell", "Launch"])
        // A new status must not open it again.
        practice.layOut()
        #expect(practice.titles.count == 3)
        #expect(workspace.sidebar.hasKeyboard)
        try practice.press(Self.right.0, Self.right.1)
        try practice.press(Self.down.0, Self.down.1)
        #expect(workspace.model.focusedPane != api)
        try practice.press(Self.enter.0, Self.enter.1)
        #expect(workspace.model.focusedPane == api)
    }

    @Test func compactModeAppliesAtOnceAndBack() throws {
        let practice = try PracticeWindow()
        let workspace = practice.workspace
        workspace.toggleSidebar()
        workspace.splitRightWithoutShell()
        practice.layOut()
        let chrome = workspace.paneLayout.chrome(of: workspace.model.focusedPane)
        workspace.toggleCompact()
        practice.layOut()
        #expect(workspace.tabStrip.frame.height == Density.compact.tabStripHeight)
        #expect(workspace.dashboard?.model.density == .compact)
        #expect(workspace.sidebar.outline.rect(ofRow: 1).height - 1 == Density.compact.sidebarPaneHeight)
        #expect(workspace.paneLayout.chrome(of: workspace.model.focusedPane) === chrome)
        workspace.toggleCompact()
        practice.layOut()
        #expect(workspace.tabStrip.frame.height == Density.normal.tabStripHeight)
        #expect(Density.current == .normal)
    }
}

private extension WorkspaceController {
    func splitRightWithoutShell() {
        model.splitFocused(axis: .vertical, newPane: PaneID())
    }
}
