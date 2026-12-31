import AgentCore
import Testing

private let agentA = PaneID(), agentB = PaneID(), shell = PaneID(), other = PaneID()

private func tab(
    _ pane: PaneID,
    name: String,
    hasAgent: Bool,
    project: String = "shop",
    goal: String? = "Spring launch",
    queued: [String] = []
) -> StopTab {
    StopTab(pane: pane, name: name, hasAgent: hasAgent, project: project, goal: goal, queuedPrompts: queued)
}

@Test func onlyTabsWithAnAgent() {
    let plan = StopPlan.make(tabs: [
        tab(agentA, name: "checkout-form", hasAgent: true),
        tab(shell, name: "Tab 3", hasAgent: false),
        tab(agentB, name: "search-speed", hasAgent: true),
    ])
    #expect(plan.panesToClose == [agentA, agentB])
    #expect(plan.question?.message.contains("checkout-form") == true)
    #expect(plan.question?.message.contains("search-speed") == true)
    #expect(plan.question?.message.contains("Tab 3") != true)
    #expect(plan.question?.cancelIsDefault == true)
}

@Test func onlyTheChosenGroup() {
    let tabs = [
        tab(agentA, name: "checkout-form", hasAgent: true, project: "shop", goal: "Spring launch"),
        tab(agentB, name: "search-speed", hasAgent: true, project: "blog", goal: "Spring launch"),
        tab(other, name: "docs", hasAgent: true, project: "blog", goal: "Docs"),
        tab(shell, name: "shell", hasAgent: false, project: "shop", goal: "Spring launch"),
    ]
    let project = StopPlan.make(tabs: tabs, group: .project("shop"))
    #expect(project.panesToClose == [agentA])
    #expect(project.question?.message.contains("checkout-form") == true)
    #expect(project.question?.message.contains("search-speed") != true)

    let goal = StopPlan.make(tabs: tabs, group: .goal("Spring launch"))
    #expect(goal.panesToClose == [agentA, agentB])
    #expect(goal.question?.message.contains("docs") != true)
}

@Test func namesQueuedPrompts() {
    let plan = StopPlan.make(tabs: [
        tab(agentA, name: "checkout-form", hasAgent: true, queued: ["Add the discount field"]),
        tab(agentB, name: "search-speed", hasAgent: true, queued: ["Speed up search", "Add a test"]),
        tab(shell, name: "Tab 3", hasAgent: false, queued: ["should stay"]),
    ])
    let text = [plan.question?.message, plan.question?.detail].compactMap { $0 }.joined(separator: " ")
    #expect(text.contains("Add the discount field"))
    #expect(text.contains("Speed up search"))
    #expect(text.contains("Add a test"))
    #expect(text.contains("should stay") != true)
}

@Test func nothingToStop() {
    let empty = StopPlan.make(tabs: [])
    #expect(empty.nothingToStop)
    #expect(empty.panesToClose.isEmpty)
    #expect(empty.question == nil)

    let shells = StopPlan.make(tabs: [tab(shell, name: "Tab 1", hasAgent: false)])
    #expect(shells.nothingToStop)
    #expect(shells.question == nil)

    let otherGroup = StopPlan.make(
        tabs: [tab(agentA, name: "checkout-form", hasAgent: true, project: "shop")],
        group: .project("blog")
    )
    #expect(otherGroup.nothingToStop)
}
