import AgentCore
import Foundation
import Testing

private let paneA = PaneID(), paneB = PaneID(), paneC = PaneID(), paneD = PaneID()
private let paneE = PaneID(), paneF = PaneID(), paneG = PaneID()

private func agent(
    _ pane: PaneID,
    _ status: AgentStatus,
    unread: Bool = false,
    name: String = "agent",
    project: String = "shop",
    goal: String? = "Spring launch",
    taskText: String? = "Do the work",
    nowLine: String = "Editing a file",
    healthNote: String? = nil,
    turns: Int = 1
) -> DashboardAgent {
    DashboardAgent(
        pane: pane, status: status, isUnread: unread, name: name, project: project, goal: goal,
        taskText: taskText, nowLine: nowLine, healthNote: healthNote, turnsCompleted: turns
    )
}

private func task(
    _ name: String, project: String = "shop", goal: String? = "Spring launch", text: String = "Write the tests"
) -> DashboardTask {
    DashboardTask(id: UUID(), name: name, project: project, goal: goal, text: text, waitLine: "After checkout-form is merged")
}

private func model(
    _ agents: [DashboardAgent], tasks: [DashboardTask] = [], grouping: DashboardGrouping = .status
) -> DashboardModel {
    DashboardModel(agents: agents, tasks: tasks, grouping: grouping)
}

private func panes(in section: DashboardModel.Section) -> [PaneID] {
    section.rows.compactMap(\.pane)
}

@Test func everyStatusHasASection() {
    let agents = [
        agent(paneA, .waitingPermission, name: "perm"),
        agent(paneB, .askingQuestion, name: "ask"),
        agent(paneC, .failed, unread: true, name: "fail"),
        agent(paneD, .working, name: "work"),
        agent(paneE, .done, unread: true, name: "done"),
        agent(paneF, .ready, name: "ready-after-turn", turns: 1),
        agent(paneG, .ready, name: "ready-no-turn", turns: 0),
        agent(PaneID(), .noAgent, name: "shell"),
    ]
    let waiting = task("later")
    let dashboard = model(agents, tasks: [waiting])

    #expect(dashboard.sections.map(\.title) == ["Needs you", "Working", "Waiting to start", "Finished"])
    #expect(Set(panes(in: dashboard.sections[0])) == [paneA, paneB, paneC])
    #expect(Set(panes(in: dashboard.sections[1])) == [paneD, paneG])
    #expect(dashboard.sections[2].rows.map(\.name) == ["later"])
    #expect(Set(panes(in: dashboard.sections[3])) == [paneE, paneF])
    #expect(dashboard.sections.allSatisfy { !$0.rows.isEmpty })

    let onlyWorking = model([agent(paneD, .working)])
    #expect(onlyWorking.sections.map(\.title) == ["Working"])
}

@Test func orderMatchesOverview() {
    // Longest in its status first, as AgentStore.summaries.
    let agents = [
        agent(paneA, .askingQuestion, name: "ask-long"),
        agent(paneB, .waitingPermission, name: "perm-short"),
        agent(paneC, .failed, unread: true, name: "fail-unread"),
        agent(paneD, .failed, unread: false, name: "fail-seen"),
        agent(paneE, .working, name: "work-long"),
        agent(paneF, .working, name: "work-short"),
        agent(paneG, .done, unread: true, name: "done-unread"),
        agent(PaneID(), .ready, name: "ready", turns: 2),
    ]
    let dashboard = model(agents)
    let overview = AgentOverview(agents.map { AgentSummary(pane: $0.pane, status: $0.status, isUnread: $0.isUnread) })

    for section in dashboard.sections where section.rows.contains(where: { $0.pane != nil }) {
        let inSection = Set(panes(in: section))
        let expected = overview.rows.map(\.pane).filter { inSection.contains($0) }
        #expect(panes(in: section) == expected)
    }
}

@Test func groupsByProjectAndGoal() {
    let agents = [
        agent(paneA, .waitingPermission, name: "a", project: "shop", goal: "Spring launch"),
        agent(paneB, .working, name: "b", project: "blog", goal: "Spring launch"),
        agent(paneC, .done, unread: true, name: "c", project: "shop", goal: nil),
        agent(paneD, .working, name: "d", project: "blog", goal: "Docs"),
        agent(paneE, .ready, name: "e", project: "shop", goal: "Spring launch", turns: 1),
    ]
    let tasks = [
        task("later-shop", project: "shop", goal: "Spring launch"),
        task("later-blog", project: "blog", goal: "Docs"),
    ]

    let byStatus = model(agents, tasks: tasks, grouping: .status)
    #expect(byStatus.sections.map(\.title) == ["Needs you", "Working", "Waiting to start", "Finished"])
    #expect(byStatus.sections.allSatisfy { $0.finishedLine == nil })

    let byProject = model(agents, tasks: tasks, grouping: .project)
    #expect(byProject.sections.map(\.title) == ["shop", "blog"])
    #expect(byProject.sections[0].finishedLine == "2 of 4 finished")
    #expect(byProject.sections[1].finishedLine == "0 of 3 finished")
    #expect(Set(panes(in: byProject.sections[0])) == [paneA, paneC, paneE])
    #expect(byProject.sections[0].rows.contains { $0.name == "later-shop" })
    #expect(Set(byProject.sections.flatMap { panes(in: $0) }) == Set(byStatus.sections.flatMap { panes(in: $0) }))

    let byGoal = model(agents, tasks: tasks, grouping: .goal)
    #expect(byGoal.sections.map(\.title) == ["Spring launch", "No goal", "Docs"])
    #expect(byGoal.sections[0].finishedLine == "1 of 4 finished")
    #expect(byGoal.sections[1].finishedLine == "1 of 1 finished")
    #expect(byGoal.sections[2].finishedLine == "0 of 2 finished")
}

@Test(arguments: [DashboardGrouping.project, .goal])
func aStatusChangeMovesNothingInAGroup(grouping: DashboardGrouping) {
    let tabOrder = [paneA, paneB, paneC]
    func rows(_ agents: [DashboardAgent]) -> [[PaneID]] {
        DashboardModel(agents: agents, tabOrder: tabOrder, grouping: grouping).sections.map { panes(in: $0) }
    }
    func inBlog(_ status: AgentStatus, unread: Bool = false) -> DashboardAgent {
        agent(paneC, status, unread: unread, project: "blog", goal: "Docs")
    }
    let before = rows([agent(paneA, .working), agent(paneB, .working), inBlog(.working)])
    #expect(before == [[paneA, paneB], [paneC]])
    // The store lists the longest in its status first, so the input order changes too.
    #expect(rows([inBlog(.waitingPermission), agent(paneB, .done, unread: true), agent(paneA, .working)]) == before)
    #expect(rows([agent(paneB, .ready), inBlog(.done, unread: true), agent(paneA, .failed)]) == before)
}

@Test func emptyDashboard() {
    let empty = model([])
    #expect(empty.isEmpty)
    #expect(empty.sections.isEmpty)
    #expect(empty.emptyMessage == DashboardModel.emptyMessage)

    let onlyShells = model([agent(paneA, .noAgent)])
    #expect(onlyShells.isEmpty)
    #expect(onlyShells.sections.isEmpty)

    let withTask = model([], tasks: [task("later")])
    #expect(!withTask.isEmpty)
    #expect(withTask.sections.map(\.title) == ["Waiting to start"])
}

@Test func healthNoteReplacesNowLine() {
    let dashboard = model([
        agent(paneA, .working, nowLine: "Running npm test", healthNote: "The same error 3 times in a row"),
    ])
    #expect(dashboard.sections[0].rows[0].nowLine == "The same error 3 times in a row")
}

@Test func handStartedAgentHasNoTaskText() {
    let dashboard = model([agent(paneA, .working, taskText: nil, nowLine: "Reading files")])
    #expect(dashboard.sections[0].rows[0].taskText == nil)
    #expect(dashboard.sections[0].rows[0].nowLine == "Reading files")
}

@Test func aStartingAgentIsListedAtOnce() {
    var starting = agent(paneA, .noAgent, nowLine: "Claude is starting")
    starting.isStarting = true
    for grouping in DashboardGrouping.allCases {
        #expect(model([starting, agent(paneB, .noAgent)], grouping: grouping).sections.flatMap { panes(in: $0) } == [paneA])
    }
    #expect(model([starting]).sections.map(\.title) == [DashboardModel.workingTitle])
}

@Test func worktreesWithoutAnAgentComeLast() {
    let left = DashboardWorktree(path: "/shop/w/old", name: "old", project: "shop", line: "2 commits ready for main")
    for grouping in DashboardGrouping.allCases {
        let dashboard = DashboardModel(agents: [agent(paneA, .done)], worktrees: [left], grouping: grouping)
        let last = dashboard.sections.last
        #expect(last?.title == DashboardModel.noAgentTitle)
        #expect(last?.rows.map(\.worktree) == ["/shop/w/old"])
        #expect(last?.rows.first?.pane == nil)
    }
}
