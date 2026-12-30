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

    public init() {}

    public func add(pane: PaneID) {
        if agents[pane] != nil { return }
        agents[pane] = PaneAgent()
        Log.status.info("pane=\(pane, privacy: .public) added")
    }

    public func remove(pane: PaneID) {
        guard let agent = agents.removeValue(forKey: pane) else { return }
        order[pane] = nil
        Log.status.info("pane=\(pane, privacy: .public) removed")
        if agent.status != .noAgent {
            onChange?(StatusChange(pane: pane, from: agent.status, to: .noAgent))
        }
    }

    public func status(of pane: PaneID) -> AgentStatus {
        agents[pane]?.status ?? .noAgent
    }

    /// Panes with an agent, longest in its status first.
    public var summaries: [AgentSummary] {
        agents.filter { $0.value.status != .noAgent }
            .sorted { (order[$0.key] ?? 0) < (order[$1.key] ?? 0) }
            .map { AgentSummary(pane: $0.key, status: $0.value.status, isUnread: $0.value.isUnread) }
    }

    public func handleHook(paneIDText: String, body: Data) {
        guard let pane = PaneID(uuidString: paneIDText) else {
            Log.status.debug("ignored reason=pane id is not a UUID")
            return
        }
        guard agents[pane] != nil else {
            Log.status.debug("ignored pane=\(pane, privacy: .public) reason=not open")
            return
        }
        guard let event = HookEvent.parse(body) else {
            Log.status.debug("ignored pane=\(pane, privacy: .public) reason=invalid event")
            return
        }
        apply(pane: pane, eventName: event.logName, text: event.alertText) { agent in
            agent.apply(event: event)
        }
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
