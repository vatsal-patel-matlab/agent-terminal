import Foundation

/// One agent that stopped at the usage limit: which conversation, and since when.
public struct LimitStop: Equatable, Sendable {
    let session: String
    let since: Date

    /// Nil when the agent did not stop for the limit, went on since then, or is gone.
    public init?(situation: PromptRule.Situation, note: HealthNote?, session: String?, since: Date?) {
        guard situation.paneOpen, situation.hasRunningCommand, situation.status == .failed,
              note?.kind == .usageLimit, let session, let since
        else { return nil }
        self.session = session
        self.since = since
    }
}

/// What the app knows about such an agent now.
public struct LimitedAgent: Equatable, Sendable {
    public var stop: LimitStop
    public var limits: AccountLimits?
    public var situation: PromptRule.Situation
    public var hasRequest: Bool

    public init(stop: LimitStop, limits: AccountLimits?, situation: PromptRule.Situation, hasRequest: Bool) {
        self.stop = stop
        self.limits = limits
        self.situation = situation
        self.hasRequest = hasRequest
    }

    /// Why "continue" cannot go in now. Nil when it can.
    var problem: String? {
        hasRequest ? "A request waits for your answer." : PromptRule.continueProblem(in: situation)
    }
}

/// The agents that the user asked to go on after their usage limit resets. Each click is good for one send.
public struct LimitContinue: Equatable, Sendable {
    public static let prompt = "continue"
    /// The limit may start again a little later than announced.
    static let waitAfterReset: TimeInterval = 60
    static let spacing: TimeInterval = 5
    /// A plan that cannot be sent does not keep the Mac awake for ever.
    static let awakeAfterDue: TimeInterval = 5 * 60

    public enum State: Equatable, Sendable {
        case unknownTime
        case offered(LimitUsage)
        /// The problem is only there when it is time to send.
        case waiting(LimitUsage, problem: String?)
    }

    private struct Plan: Equatable, Sendable {
        var stop: LimitStop
        /// A copy, because the board forgets a limit as soon as it starts again.
        var limit: LimitUsage
        var sendAt: Date { limit.resetsAt.addingTimeInterval(LimitContinue.waitAfterReset) }
    }

    private var plans: [PaneID: Plan] = [:]
    private var lastSentAt: Date?

    public init() {}

    public func state(of pane: PaneID, agent: LimitedAgent, now: Date) -> State {
        if let plan = plans[pane], plan.stop == agent.stop {
            return .waiting(plan.limit, problem: now >= plan.sendAt ? agent.problem : nil)
        }
        return agent.limits?.full(at: now).map(State.offered) ?? .unknownTime
    }

    /// Only for a click of the user.
    public mutating func add(_ pane: PaneID, agent: LimitedAgent, now: Date) {
        guard case .offered(let limit) = state(of: pane, agent: agent, now: now) else { return }
        plans[pane] = Plan(stop: agent.stop, limit: limit)
    }

    public mutating func cancel(_ pane: PaneID) {
        plans[pane] = nil
    }

    public func keepsAwake(at now: Date) -> Bool {
        plans.values.contains { now < $0.sendAt.addingTimeInterval(Self.awakeAfterDue) }
    }

    /// The pane that gets "continue" now. Its plan is used up. Plans of agents that went on by hand end here.
    public mutating func advance(now: Date, agent: (PaneID) -> LimitedAgent?) -> PaneID? {
        plans = plans.filter { agent($0.key)?.stop == $0.value.stop }
        // A clock that was set back must not hold the others.
        if let lastSentAt, abs(now.timeIntervalSince(lastSentAt)) < Self.spacing { return nil }
        let next = plans.filter { now >= $0.value.sendAt }
            .sorted { $0.value.sendAt < $1.value.sendAt }
            .first { agent($0.key).map { $0.problem == nil } ?? false }?.key
        guard let next else { return nil }
        plans[next] = nil
        lastSentAt = now
        return next
    }
}

extension AccountLimits {
    /// The limit that stopped the agent: the fullest one, and of two equal ones the later reset.
    /// Nil when none is nearly full, because then it was a short limit of the server.
    func full(at now: Date) -> LimitUsage? {
        let limits = current(at: now)
        return [limits.fiveHour, limits.sevenDay].compactMap { $0 }.filter(\.isNearlyFull)
            .max { ($0.percent, $0.resetsAt) < ($1.percent, $1.resetsAt) }
    }
}

extension LimitContinue.State {
    public var isOffered: Bool {
        if case .offered = self { return true }
        return false
    }

    public var isWaiting: Bool {
        if case .waiting = self { return true }
        return false
    }

    public func note(now: Date) -> String {
        switch self {
        case .unknownTime: return "Usage limit reached. The app does not know when it resets."
        case .offered: return "Usage limit reached"
        case .waiting(let limit, nil): return "Continues at \(limit.timeText(now: now))"
        case .waiting(_, let problem?): return "Not continued yet. \(problem)"
        }
    }

    /// Nil when there is nothing to press.
    public func button(now: Date) -> String? {
        switch self {
        case .unknownTime: return nil
        case .offered(let limit): return "Continue at \(limit.timeText(now: now))"
        case .waiting: return "Cancel"
        }
    }

    public func spokenButton(now: Date) -> String? {
        isWaiting ? "Cancel. \(note(now: now))" : button(now: now).map { "\($0), when the usage limit resets" }
    }
}
