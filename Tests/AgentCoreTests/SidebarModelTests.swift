import AgentCore
import Testing

private let a = PaneID(), b = PaneID(), c = PaneID(), d = PaneID()

private func pane(
    _ id: PaneID, _ title: String, in project: String = "/shop", goal: String? = nil, worktree: String? = nil
) -> SidebarPane {
    SidebarPane(
        pane: id, title: title, project: project, projectName: String(project.split(separator: "/").last ?? ""),
        goal: goal, worktree: worktree, worktreeName: worktree.map { "branch of \($0)" } ?? ""
    )
}

private func workspace(_ panes: [PaneID]) -> WorkspaceModel {
    var model = WorkspaceModel(initialPane: panes[0])
    panes.dropFirst().forEach { model.addTab($0) }
    return model
}

@Test func sidebarGroupsByProjectThenTaskInTabOrder() {
    let model = SidebarModel(panes: [
        pane(a, "api", goal: "Launch"), pane(b, "notes", in: "/home"), pane(c, "web", goal: " Launch "), pane(d, "shell"),
    ])
    #expect(model.projects.map(\.title) == ["shop", "home"])
    #expect(model.projects[0].panes == [a, c, d])
    #expect(model.projects[0].children.map(\.title) == ["Launch", "shell"])
    #expect(model.projects[0].children[0].children.map(\.pane) == [a, c])
    #expect(model.projects[1].children.map(\.pane) == [b])
}

@Test func sidebarSkipsATaskThatSaysNothing() {
    let model = SidebarModel(panes: [
        pane(a, "shell"), pane(b, "branch of /w/login", worktree: "/w/login"), pane(c, "fix", worktree: "/w/pay"),
        pane(d, "other", goal: "  "), pane(PaneID(), "docs", goal: "Docs"),
    ])
    #expect(model.projects[0].children.map(\.title) == ["shell", "branch of /w/login", "branch of /w/pay", "other", "docs"])
    #expect(model.projects[0].children.map { $0.children.count } == [0, 0, 1, 0, 0])
}

@Test func sidebarWithOddInput() {
    #expect(SidebarModel().projects.isEmpty)
    let model = SidebarModel(panes: [
        pane(a, "", in: ""), pane(a, "again"),
        SidebarPane(pane: b, title: "x", project: "/p", projectName: "p", worktree: "/w/one"),
        // The same goal in another project is another task.
        pane(c, "1", in: "/p", goal: "Same"), pane(d, "2", in: "/q", goal: "Same"),
    ])
    #expect(model.projects.map(\.title) == [DashboardModel.noProjectTitle, "p", "q"])
    #expect(model.projects[0].panes == [a])
    #expect(model.projects[1].children.map(\.title) == ["one", "Same"])
    #expect(model.projects[1].children[1].id != model.projects[2].children[0].id)
}

@Test func draggingReordersPanesOfAProject() {
    let model = SidebarModel(panes: [pane(a, "a"), pane(b, "b", in: "/other"), pane(c, "c"), pane(d, "d")])
    let tabs = workspace([a, b, c, d])
    #expect(model.moving(d, toGap: 0, in: .project("/shop"), of: tabs)?.tabs == [d, a, b, c])
    #expect(model.moving(c, toGap: 3, in: .project("/shop"), of: tabs)?.tabs == [a, b, d, c])
    // The project keeps its place, although its first pane moved down.
    let moved = model.moving(a, toGap: 3, in: .project("/shop"), of: tabs)
    #expect(moved?.tabs == [c, d, a, b])
    #expect(moved?.focusedPane == a)
}

@Test func draggingPastATaskGoesPastAllItsPanes() {
    let model = SidebarModel(panes: [pane(a, "a"), pane(b, "b", goal: "G"), pane(c, "c", goal: "G"), pane(d, "d")])
    let tabs = workspace([a, b, c, d])
    #expect(model.moving(a, toGap: 2, in: .project("/shop"), of: tabs)?.tabs == [b, c, a, d])
    let task = SidebarModel.ID.goal("G", project: "/shop")
    #expect(model.moving(c, toGap: 0, in: task, of: tabs)?.tabs == [a, c, b, d])
}

@Test func draggingIsRefusedWhereNothingWouldShow() {
    let model = SidebarModel(panes: [pane(a, "a"), pane(b, "b"), pane(c, "c", in: "/other")])
    let tabs = workspace([a, b, c])
    let shop = SidebarModel.ID.project("/shop")
    for gap in [-1, 0, 1, 9] { #expect(model.moving(a, toGap: gap, in: shop, of: tabs) == nil) }
    #expect(model.moving(a, toGap: 0, in: .project("/other"), of: tabs) == nil)
    #expect(model.moving(a, toGap: 0, in: .project("/gone"), of: tabs) == nil)
    #expect(model.moving(PaneID(), toGap: 0, in: shop, of: tabs) == nil)
}

@Test func draggingNeverBreaksTheSplitOfOtherPanes() {
    var tabs = workspace([a, b])
    tabs.splitFocused(axis: .vertical, newPane: c)
    let model = SidebarModel(panes: [pane(a, "a"), pane(b, "b"), pane(c, "c")])
    let shop = SidebarModel.ID.project("/shop")
    #expect(model.moving(a, toGap: 2, in: shop, of: tabs) == nil)
    #expect(model.moving(a, toGap: 3, in: shop, of: tabs)?.groups.count == 2)
}

@Test func panelsLeaveRoomForTheTerminals() {
    func widths(_ window: Double, _ sidebar: Double, _ git: Double) -> [Double] {
        let widths = PanelWidths(window: window, sidebar: sidebar, gitPanel: git, minGitPanel: 340)
        return [widths.sidebar, widths.gitPanel]
    }
    #expect(widths(1400, 230, 400) == [230, 400])
    #expect(widths(1400, 0, 0) == [0, 0])
    #expect(widths(1000, 300, 600) == [300, 420])
    #expect(widths(800, 300, 600) == [180, 340])
    // The smallest window with both open has no room for the sidebar.
    #expect(widths(720, 230, 340) == [0, 340])
    #expect(widths(720, 480, 0) == [440, 0])
    for width in [100.0, 720, 900, 1400] {
        #expect(width - widths(width, 480, 0)[0] >= min(width, PanelWidths.minTerminals))
    }
}

@Test func gitBarIsImportantOnlyWithATrouble() {
    var status = GitStatus.unknown
    #expect(!GitBarText.isImportant(status: nil, sharedWith: nil))
    status.kind = .ready
    status.changedCount = 3
    #expect(!GitBarText.isImportant(status: status, sharedWith: ""))
    #expect(GitBarText.isImportant(status: status, sharedWith: "also used by api"))
    status.conflictedFiles = ["a.txt"]
    #expect(GitBarText.isImportant(status: status, sharedWith: nil))
    status.conflictedFiles = []
    status.kind = .mergeInProgress
    #expect(GitBarText.isImportant(status: status, sharedWith: nil))
}
