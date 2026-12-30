import AgentCore
import Foundation
import Testing

@MainActor
@Test func eventsForUnknownOrRemovedPanesAreIgnored() throws {
    let store = AgentStore()
    var changes: [PaneID] = []
    store.onChange = { changes.append($0) }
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

    store.remove(pane: pane)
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

private func body(_ event: String, extra: [String: Any] = [:]) throws -> Data {
    var object: [String: Any] = [
        "session_id": "store-session",
        "hook_event_name": event,
    ]
    extra.forEach { object[$0.key] = $0.value }
    return try JSONSerialization.data(withJSONObject: object)
}
