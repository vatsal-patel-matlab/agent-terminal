import AgentCore
import AppKit
import Testing
@testable import AgentTerminal

/// Zen mode, compact mode, the sidebar and the Git panel all change the same layout.
@MainActor
@Suite(.serialized)
struct MergedModesTests {
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800), styleMask: [.titled, .fullSizeContentView],
        backing: .buffered, defer: true
    )
    private let workspace: WorkspaceController

    init() throws {
        workspace = try PracticeHome.workspace()
        window.isReleasedWhenClosed = false
        workspace.attach(to: window)
    }

    @Test func zenHidesEverythingAlsoWhenCompactModeChangesMeanwhile() {
        defer { workspace.settings.update { $0.compact = false } }
        workspace.settings.update { $0.showsSidebar = true }
        workspace.gitPanelVisible = true
        workspace.layoutGitPanel()
        #expect(!workspace.sidebar.isHidden)
        #expect(!workspace.gitPanel.isHidden)
        _ = workspace.zen.toggle(isFullScreen: true)
        workspace.layoutTabStrip()
        workspace.layoutGitPanel()
        workspace.settings.update { $0.compact = true }
        #expect(workspace.sidebar.isHidden)
        #expect(workspace.gitPanel.isHidden)
        #expect(workspace.tabStrip.isHidden)
        #expect(workspace.tabStripHeight?.constant == Theme.paneGap)
        #expect(workspace.paneLayoutTrailing?.constant == 0)
        #expect(workspace.paneLayoutLeading?.constant == 0)
        _ = workspace.zen.toggle(isFullScreen: true)
        workspace.layoutTabStrip()
        workspace.layoutGitPanel()
        #expect(!workspace.sidebar.isHidden)
        #expect(!workspace.gitPanel.isHidden)
        #expect(workspace.tabStripHeight?.constant == TabStripView.height)
    }

    @Test func theAnimationSwitchStopsAllMotion() {
        defer { workspace.settings.update { $0.animates = true } }
        workspace.settings.update { $0.animates = false }
        #expect(!Motion.isAllowed)
    }
}
