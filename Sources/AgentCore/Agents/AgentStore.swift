import Foundation

@MainActor
public final class AgentStore {
    public var onChange: ((PaneID) -> Void)?
    private var agents: [PaneID: PaneAgent] = [:]

    public init() {}

    public func add(pane: PaneID) {
        if agents[pane] != nil { return }
        agents[pane] = PaneAgent()
        Log.status.info("pane=\(pane, privacy: .public) added")
    }

    public func remove(pane: PaneID) {
        guard agents.removeValue(forKey: pane) != nil else { return }
        Log.status.info("pane=\(pane, privacy: .public) removed")
    }

    public func status(of pane: PaneID) -> AgentStatus {
        agents[pane]?.status ?? .noAgent
    }

    public func handleHook(paneIDText: String, body: Data) {
        guard let pane = PaneID(uuidString: paneIDText) else {
            Log.status.debug("ignored reason=pane id is not a UUID")
            return
        }
        guard var agent = agents[pane] else {
            Log.status.debug("ignored pane=\(pane, privacy: .public) reason=not open")
            return
        }
        guard let event = HookEvent.parse(body) else {
            Log.status.debug("ignored pane=\(pane, privacy: .public) reason=invalid event")
            return
        }
        let outcome = agent.apply(event: event)
        agents[pane] = agent
        record(outcome, pane: pane, eventName: event.logName)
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

    private func apply(pane: PaneID, eventName: String, body: (inout PaneAgent) -> PaneApplyOutcome) {
        guard var agent = agents[pane] else { return }
        let outcome = body(&agent)
        agents[pane] = agent
        record(outcome, pane: pane, eventName: eventName)
    }

    private func record(_ outcome: PaneApplyOutcome, pane: PaneID, eventName: String) {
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
            onChange?(pane)
        }
    }
}
