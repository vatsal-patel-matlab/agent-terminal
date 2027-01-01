import Foundation

public struct StatusChange: Equatable, Sendable {
    public let pane: PaneID
    /// The same as `to` when only "unread" changed.
    public let from: AgentStatus
    public let to: AgentStatus
    /// Short text for an alert. Use it now; the store does not keep it.
    public let text: String?

    public init(pane: PaneID, from: AgentStatus, to: AgentStatus, text: String? = nil) {
        self.pane = pane
        self.from = from
        self.to = to
        self.text = text
    }
}

@MainActor
public final class AgentStore {
    public var onChange: ((StatusChange) -> Void)?
    private var agents: [PaneID: PaneAgent] = [:]
    /// Counts up at each status change, so a smaller number means longer in that status.
    private var order: [PaneID: Int] = [:]
    private var lastOrder = 0
    private var since: [PaneID: Date] = [:]
    private let now: () -> Date

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    public func add(pane: PaneID) {
        if agents[pane] != nil { return }
        agents[pane] = PaneAgent()
        Log.status.info("pane=\(pane, privacy: .public) added")
    }

    public func remove(pane: PaneID) {
        guard let agent = agents.removeValue(forKey: pane) else { return }
        order[pane] = nil
        since[pane] = nil
        Log.status.info("pane=\(pane, privacy: .public) removed")
        if agent.status != .noAgent {
            onChange?(StatusChange(pane: pane, from: agent.status, to: .noAgent))
        }
    }

    public func status(of pane: PaneID) -> AgentStatus {
        agents[pane]?.status ?? .noAgent
    }

    /// The id of the Claude session that runs in the pane now, as Claude reports it.
    public func sessionID(of pane: PaneID) -> String? {
        agents[pane]?.ownerSession
    }

    /// The Claude conversation that is open in the pane, to open it again later.
    public func session(of pane: PaneID) -> SavedSession? {
        agents[pane]?.session
    }

    /// When the pane came into its status.
    public func statusSince(of pane: PaneID) -> Date? {
        since[pane]
    }

    /// Panes with an agent, longest in its status first.
    public var summaries: [AgentSummary] {
        agents.filter { $0.value.status != .noAgent }
            .sorted { (order[$0.key] ?? 0) < (order[$1.key] ?? 0) }
            .map { AgentSummary(pane: $0.key, status: $0.value.status, isUnread: $0.value.isUnread) }
    }

    /// The event when this pane accepted it. Nil when the pane is closed or the event is not its agent's.
    @discardableResult
    public func handleHook(paneIDText: String, body: Data) -> HookEvent? {
        guard let pane = PaneID(uuidString: paneIDText) else {
            Log.status.debug("ignored reason=pane id is not a UUID")
            return nil
        }
        guard agents[pane] != nil else {
            Log.status.debug("ignored pane=\(pane, privacy: .public) reason=not open")
            return nil
        }
        guard let event = HookEvent.parse(body) else {
            Log.status.debug("ignored pane=\(pane, privacy: .public) reason=invalid event")
            return nil
        }
        var accepted = false
        apply(pane: pane, eventName: event.logName, text: event.alertText) { agent in
            let outcome = agent.apply(event: event)
            if case .ignored(let reason) = outcome {
                accepted = reason == "unknown event"
            } else {
                accepted = true
            }
            return outcome
        }
        return accepted ? event : nil
    }

    public func handleKey(_ key: PaneKey, pane: PaneID) {
        apply(pane: pane, eventName: "key") { agent in
            agent.apply(key: key)
        }
    }

    public func handleViewed(pane: PaneID) {
        apply(pane: pane, eventName: "viewed") { agent in
            agent.viewed()
        }
    }

    public func handleProcessGone(pane: PaneID) {
        apply(pane: pane, eventName: "processGone") { agent in
            agent.agentProcessGone()
        }
    }

    public func handlePaste(pane: PaneID) {
        guard var agent = agents[pane] else { return }
        agent.notePaste()
        agents[pane] = agent
    }

    public func hasUnsentText(in pane: PaneID) -> Bool {
        agents[pane]?.hasUnsentText ?? false
    }

    public func isOpen(_ pane: PaneID) -> Bool {
        agents[pane] != nil
    }

    public func handleAnswered(pane: PaneID, agentID: String?, stillWaiting: Bool) {
        apply(pane: pane, eventName: "answered") { agent in
            agent.answered(by: agentID, stillWaiting: stillWaiting)
        }
    }

    private func apply(pane: PaneID, eventName: String, text: String? = nil, body: (inout PaneAgent) -> PaneApplyOutcome) {
        guard var agent = agents[pane] else { return }
        let wasUnread = agent.isUnread
        let outcome = body(&agent)
        agents[pane] = agent
        log(outcome, pane: pane, eventName: eventName)
        if case .changed(let from, let to) = outcome {
            // Between permission and question the agent is still waiting, so it keeps its place.
            if !(from.isWaitingOrAsking && to.isWaitingOrAsking) {
                lastOrder += 1
                order[pane] = lastOrder
                since[pane] = now()
            }
            onChange?(StatusChange(pane: pane, from: from, to: to, text: text))
        } else if wasUnread != agent.isUnread {
            onChange?(StatusChange(pane: pane, from: agent.status, to: agent.status))
        }
    }

    private func log(_ outcome: PaneApplyOutcome, pane: PaneID, eventName: String) {
        switch outcome {
        case .ignored(let reason):
            Log.status.debug(
                "ignored pane=\(pane, privacy: .public) reason=\(reason, privacy: .public) event=\(eventName, privacy: .public)"
            )
        case .unchanged:
            break
        case .changed(let from, let to):
            Log.status.info(
                "pane=\(pane, privacy: .public) \(from.logName, privacy: .public) -> \(to.logName, privacy: .public) event=\(eventName, privacy: .public)"
            )
        }
    }
}
