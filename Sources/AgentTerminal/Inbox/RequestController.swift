import AgentCore
import Foundation

/// Owns every held request and the one way to answer it.
@MainActor
final class RequestController {
    enum AnswerResult {
        case sent
        case noLongerWaiting
    }

    enum Decision {
        case allow
        case deny(String)
        case answer([QuestionForm.Choice])
    }

    private let store: AgentStore
    private let isOnScreen: (PaneID) -> Bool
    private var held = HeldRequests()
    private var replies: [HeldRequest.ID: HookReply] = [:]
    /// You use the phone, so requests of this pane also wait while its tab is on screen.
    var isAway: (PaneID) -> Bool = { _ in false }
    var onChange: (() -> Void)?
    var onAnswered: ((PaneID) -> Void)?

    init(store: AgentStore, isOnScreen: @escaping (PaneID) -> Bool) {
        self.store = store
        self.isOnScreen = isOnScreen
    }

    var requests: [HeldRequest] { held.list }

    func request(_ id: HeldRequest.ID) -> HeldRequest? {
        held.list.first { $0.id == id }
    }

    func oldest(in pane: PaneID) -> HeldRequest? {
        held.list.first { $0.pane == pane }
    }

    func waitingWithoutHold() -> [PaneID] {
        let heldPanes = Set(held.list.map(\.pane))
        return store.summaries.filter { $0.status.isWaitingOrAsking && !heldPanes.contains($0.pane) }.map(\.pane)
    }

    /// The accepted event, if this pane's agent took it. Holding is a side effect.
    func handle(paneIDText: String, body: Data, canAnswer: Bool, reply: HookReply) -> HookEvent? {
        let accepted = store.handleHook(paneIDText: paneIDText, body: body)
        guard let pane = PaneID(uuidString: paneIDText) else { return accepted }
        if let event = accepted {
            end(held.takeEnded(by: event, in: pane), reason: "claude went on")
        }
        guard let event = accepted ?? HookEvent.parse(body),
              let content = HoldRule.content(
                of: event, body: body,
                in: HoldRule.Situation(
                    canAnswer: canAnswer, isAccepted: accepted != nil,
                    isOnScreen: isOnScreen(pane), heldCount: held.list.count,
                    isAway: isAway(pane)
                )
              )
        else { return accepted }
        let request = HeldRequest(
            pane: pane, sessionID: event.sessionID, agentID: event.agentID, arrivedAt: Date(), content: content
        )
        held.add(request)
        replies[request.id] = reply
        reply.hold()
        reply.onClosed = { [weak self] in
            self?.drop(request.id, reason: "closed")
        }
        reply.onExpired = { [weak self] in
            self?.drop(request.id, reason: "time is up")
        }
        Log.inbox.info("held pane=\(pane, privacy: .public) id=\(request.id.uuidString.prefix(8), privacy: .public)")
        onChange?()
        return accepted
    }

    func release(_ panes: [PaneID]) {
        for pane in panes where !isAway(pane) {
            release(held.takeAll(in: pane), reason: "pane on screen")
        }
    }

    func releaseAll() {
        let panes = Set(held.list.map(\.pane))
        for pane in panes {
            release(held.takeAll(in: pane), reason: "quit")
        }
    }

    func paneClosed(_ pane: PaneID) {
        release(held.takeAll(in: pane), reason: "pane closed")
    }

    func answer(_ id: HeldRequest.ID, _ decision: Decision) -> AnswerResult {
        guard let request = held.take(id), let reply = replies.removeValue(forKey: id) else {
            return .noLongerWaiting
        }
        let bytes: Data?
        switch (request.content, decision) {
        case (.tool, .allow):
            bytes = ClaudeReply.allow()
        case (.tool, .deny(let reason)):
            bytes = ClaudeReply.deny(reason: reason)
        case (.question(let form), .answer(let choices)):
            bytes = ClaudeReply.answer(form, choices)
        default:
            bytes = nil
        }
        guard let bytes else {
            held.add(request)
            replies[id] = reply
            return .noLongerWaiting
        }
        reply.send(bytes)
        let stillWaiting = held.list.contains { $0.pane == request.pane && $0.agentID == request.agentID }
        store.handleAnswered(pane: request.pane, agentID: request.agentID, stillWaiting: stillWaiting)
        Log.inbox.info("answered pane=\(request.pane, privacy: .public) id=\(id.uuidString.prefix(8), privacy: .public)")
        onAnswered?(request.pane)
        onChange?()
        return .sent
    }

    private func end(_ requests: [HeldRequest], reason: String) {
        release(requests, reason: reason)
    }

    private func release(_ requests: [HeldRequest], reason: String) {
        guard !requests.isEmpty else { return }
        for request in requests {
            replies.removeValue(forKey: request.id)?.send(ClaudeReply.release)
            Log.inbox.info(
                "released pane=\(request.pane, privacy: .public) id=\(request.id.uuidString.prefix(8), privacy: .public) reason=\(reason, privacy: .public)"
            )
        }
        onChange?()
    }

    private func drop(_ id: HeldRequest.ID, reason: String) {
        guard held.take(id) != nil else { return }
        replies[id] = nil
        Log.inbox.info("removed id=\(id.uuidString.prefix(8), privacy: .public) reason=\(reason, privacy: .public)")
        onChange?()
    }
}
