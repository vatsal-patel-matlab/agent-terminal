import AgentCore
import Foundation
import Testing

@MainActor
@Test func eventsForUnknownOrRemovedPanesAreIgnored() throws {
    let store = AgentStore()
    var changes: [PaneID] = []
    store.onChange = { changes.append($0.pane) }
    let pane = try #require(PaneID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"))
    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("UserPromptSubmit"))
    #expect(store.status(of: pane) == .noAgent)
    #expect(changes.isEmpty)

    store.handleHook(paneIDText: "not-a-uuid", body: try body("UserPromptSubmit"))
    #expect(changes.isEmpty)

    store.add(pane: pane)
    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("UserPromptSubmit"))
    #expect(store.status(of: pane) == .working)
    #expect(changes == [pane])

    changes.removeAll()
    store.remove(pane: pane)
    #expect(changes == [pane])
    changes.removeAll()
    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("Stop"))
    #expect(store.status(of: pane) == .noAgent)
    #expect(changes.isEmpty)
}

@MainActor
@Test func onChangeFiresOnlyOnRealChanges() throws {
    let store = AgentStore()
    let pane = try #require(PaneID(uuidString: "11111111-2222-3333-4444-555555555555"))
    store.add(pane: pane)
    var count = 0
    store.onChange = { _ in count += 1 }

    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("SessionStart", extra: ["source": "startup"]))
    #expect(count == 1)
    #expect(store.status(of: pane) == .ready)

    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("PreToolUse", extra: ["tool_name": "Bash"]))
    #expect(count == 1)

    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("UserPromptSubmit"))
    #expect(count == 2)
    #expect(store.status(of: pane) == .working)

    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("PostToolUse"))
    #expect(count == 2)

    store.handleKey(.other, pane: pane)
    #expect(count == 2)
}

@MainActor
@Test func unknownEventAndBrokenJSONAreIgnored() throws {
    let store = AgentStore()
    let pane = try #require(PaneID(uuidString: "99999999-8888-7777-6666-555555555555"))
    store.add(pane: pane)
    var count = 0
    store.onChange = { _ in count += 1 }
    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("UserPromptSubmit"))
    #expect(store.status(of: pane) == .working)
    count = 0
    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("Banana"))
    store.handleHook(paneIDText: pane.rawValue.uuidString, body: Data("{".utf8))
    store.handleHook(paneIDText: pane.rawValue.uuidString, body: Data("[]".utf8))
    #expect(store.status(of: pane) == .working)
    #expect(count == 0)
}

@MainActor
@Test func viewedAndProcessGoneUseTheStore() throws {
    let store = AgentStore()
    let pane = try #require(PaneID(uuidString: "12345678-1234-1234-1234-1234567890AB"))
    store.add(pane: pane)
    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("Stop"))
    #expect(store.status(of: pane) == .done)
    store.handleViewed(pane: pane)
    #expect(store.status(of: pane) == .ready)
    store.handleHook(paneIDText: pane.rawValue.uuidString, body: try body("UserPromptSubmit"))
    store.handleProcessGone(pane: pane)
    #expect(store.status(of: pane) == .noAgent)
}

@MainActor
private func storeWithPanes(_ count: Int) -> (AgentStore, [PaneID]) {
    let store = AgentStore()
    let panes = (0 ..< count).map { _ in PaneID() }
    panes.forEach(store.add)
    return (store, panes)
}

@MainActor
@Test func theTextIsPassedOnOnce() throws {
    let (store, panes) = storeWithPanes(1)
    let id = panes[0].rawValue.uuidString
    var changes: [StatusChange] = []
    store.onChange = { changes.append($0) }
    let request: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "touch a.txt"]]
    store.handleHook(paneIDText: id, body: try body("PermissionRequest", extra: request))
    store.handleHook(paneIDText: id, body: try body("Notification", extra: ["notification_type": "permission_prompt"]))
    #expect(changes.count == 1)
    #expect(changes.first?.text?.contains("touch a.txt") == true)
    store.handleKey(.digit, pane: panes[0])
    #expect(changes.last == StatusChange(pane: panes[0], from: .waitingPermission, to: .working))
    store.handleHook(paneIDText: id, body: try body("PermissionRequest", extra: request))
    #expect(changes.count == 3)
}

@MainActor
@Test func removingAPaneWithoutAnAgentIsSilent() {
    let (store, panes) = storeWithPanes(1)
    store.onChange = { _ in Issue.record("nothing changed") }
    store.remove(pane: panes[0])
}

@MainActor
@Test func failedIsUnreadUntilSeenAndUnreadAgainNextTime() throws {
    let (store, panes) = storeWithPanes(1)
    let id = panes[0].rawValue.uuidString
    var changes: [StatusChange] = []
    for look in [{ store.handleViewed(pane: panes[0]) }, { store.handleKey(.other, pane: panes[0]) }] {
        store.handleHook(paneIDText: id, body: try body("UserPromptSubmit"))
        store.handleHook(paneIDText: id, body: try body("StopFailure"))
        #expect(store.summaries.map(\.isUnread) == [true])
        store.onChange = { changes.append($0) }
        look()
        look()
        store.onChange = nil
        #expect(store.summaries.map(\.isUnread) == [false])
        #expect(store.status(of: panes[0]) == .failed)
    }
    let seen = StatusChange(pane: panes[0], from: .failed, to: .failed)
    #expect(changes == [seen, seen])
}

@MainActor
@Test func theLongestWaitComesFirst() throws {
    let (store, panes) = storeWithPanes(3)
    func send(_ event: String, _ index: Int, tool: String = "Bash") throws {
        store.handleHook(paneIDText: panes[index].rawValue.uuidString, body: try body(event, extra: ["tool_name": tool]))
    }
    for index in [1, 0, 2] { try send("PermissionRequest", index) }
    #expect(store.summaries.map(\.pane) == [panes[1], panes[0], panes[2]])
    try send("PermissionRequest", 1, tool: "AskUserQuestion")
    #expect(store.summaries.first == AgentSummary(pane: panes[1], status: .askingQuestion, isUnread: false))
    store.handleKey(.escape, pane: panes[1])
    try send("PermissionRequest", 1)
    #expect(store.summaries.map(\.pane) == [panes[0], panes[2], panes[1]])
}

private func body(_ event: String, extra: [String: Any] = [:]) throws -> Data {
    var object: [String: Any] = [
        "session_id": "store-session",
        "hook_event_name": event,
    ]
    extra.forEach { object[$0.key] = $0.value }
    return try JSONSerialization.data(withJSONObject: object)
}
