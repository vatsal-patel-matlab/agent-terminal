import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

@MainActor
struct InboxPanelTests {
    private let store = AgentStore()
    private let requests: RequestController
    private let inbox: InboxPanel

    init() {
        requests = RequestController(store: store, isOnScreen: { _ in false })
        inbox = InboxPanel(requests: requests, store: store, placeOf: { _ in "" }, folderOf: { _ in "" }, onOpen: { _ in })
    }

    private func ask(_ command: String) throws -> UUID {
        let pane = PaneID(), session = pane.rawValue.uuidString
        store.add(pane: pane)
        func send(_ fields: [String: Any]) throws {
            let body = try JSONSerialization.data(withJSONObject: fields.merging(["session_id": session]) { $1 })
            _ = requests.handle(paneIDText: session, body: body, canAnswer: true, reply: HookReply { _ in })
        }
        try send(["hook_event_name": "UserPromptSubmit", "prompt": "Do it"])
        try send(["hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": ["command": command]])
        return try #require(requests.requests.last?.id)
    }

    @Test func nothingIsAllowedWhileAReasonToDenyIsWritten() throws {
        let id = try ask("rm -rf build")
        inbox.select(.held(id))
        inbox.beginDeny()
        #expect(inbox.model.denying)
        inbox.allow()
        #expect(requests.requests.count == 1)
    }

    @Test func aReasonIsNeverForAnotherRequest() throws {
        let first = try ask("one"), second = try ask("two")
        inbox.select(.held(first))
        inbox.beginDeny()
        inbox.model.denyReason = "Not this one"
        inbox.select(.held(second))
        #expect(!inbox.model.denying)
    }
}
