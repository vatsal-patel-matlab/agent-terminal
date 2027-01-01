import Foundation
import Testing
@testable import AgentCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let reset = now.addingTimeInterval(3600)
private let due = reset.addingTimeInterval(LimitContinue.waitAfterReset)
private let pane = PaneID()

private func situation(_ status: AgentStatus = .failed, unsent: Bool = false, running: Bool = true) -> PromptRule.Situation {
    PromptRule.Situation(
        paneOpen: true, status: status, hasRunningCommand: running, bracketedPaste: true, hasUnsentText: unsent
    )
}

private func agent(
    fiveHour: Int? = 100, sevenDay: Int? = nil, session: String = "a", since: Date = now,
    situation: PromptRule.Situation = situation(), kind: HealthNote.Kind = .usageLimit, hasRequest: Bool = false
) -> LimitedAgent? {
    LimitStop(situation: situation, note: HealthNote(kind: kind, text: ""), session: session, since: since).map {
        LimitedAgent(
            stop: $0,
            limits: AccountLimits(
                fiveHour: fiveHour.map { LimitUsage(percent: $0, resetsAt: reset) },
                sevenDay: sevenDay.map { LimitUsage(percent: $0, resetsAt: reset.addingTimeInterval(86400)) }
            ),
            situation: situation, hasRequest: hasRequest
        )
    }
}

private func offeredReset(_ agent: LimitedAgent?, at time: Date = now) throws -> Date? {
    guard case .offered(let limit) = LimitContinue().state(of: pane, agent: try #require(agent), now: time) else { return nil }
    return limit.resetsAt
}

private func planned() throws -> LimitContinue {
    var plans = LimitContinue()
    plans.add(pane, agent: try #require(agent()), now: now)
    return plans
}

@Test func offersTheResetOfTheFullLimit() throws {
    let later = reset.addingTimeInterval(86400)
    #expect(try offeredReset(agent()) == reset)
    #expect(try offeredReset(agent(fiveHour: 100, sevenDay: 92)) == reset)
    #expect(try offeredReset(agent(fiveHour: 20, sevenDay: 100)) == later)
    #expect(try offeredReset(agent(fiveHour: 100, sevenDay: 100)) == later)
}

@Test func offersNothingWithoutAFullLimit() throws {
    #expect(try offeredReset(agent(fiveHour: 40, sevenDay: 10)) == nil)
    #expect(try offeredReset(agent(fiveHour: nil)) == nil)
    #expect(try offeredReset(agent(), at: reset) == nil)
    var plans = LimitContinue()
    plans.add(pane, agent: try #require(agent(fiveHour: nil)), now: now)
    #expect(plans == LimitContinue())
}

@Test func onlyAnAgentThatTheLimitStoppedCounts() {
    #expect(agent(kind: .serverProblem) == nil)
    #expect(agent(situation: situation(.working)) == nil)
    #expect(agent(situation: situation(running: false)) == nil)
}

@Test func sendsOnceAfterTheResetAlsoWhenTheMacSlept() throws {
    var plans = try planned()
    // The board forgets the limit at the reset.
    let stopped = agent(fiveHour: nil)
    #expect(plans.advance(now: due.addingTimeInterval(-1)) { _ in stopped } == nil)
    let woke = due.addingTimeInterval(7200)
    #expect(plans.advance(now: woke) { _ in stopped } == pane)
    #expect(plans.advance(now: woke.addingTimeInterval(60)) { _ in stopped } == nil)
}

@Test func neverSendsWithoutAClickOrAfterCancel() throws {
    var plans = LimitContinue()
    #expect(plans.advance(now: due) { _ in agent() } == nil)
    plans = try planned()
    plans.cancel(pane)
    #expect(plans.advance(now: due) { _ in agent() } == nil)
}

@Test(arguments: [
    nil, agent(session: "b"), agent(since: now.addingTimeInterval(60)),
]) func endsWhenTheAgentWentOnOrIsGone(_ changed: LimitedAgent?) throws {
    var plans = try planned()
    #expect(plans.advance(now: now) { _ in changed } == nil)
    #expect(!plans.keepsAwake(at: now))
    #expect(plans.advance(now: due) { _ in agent() } == nil)
}

@Test func waitsForUnsentTextAndRequestsButNotAwakeForEver() throws {
    var plans = try planned()
    #expect(plans.advance(now: due) { _ in agent(situation: situation(unsent: true)) } == nil)
    #expect(plans.advance(now: due) { _ in agent(hasRequest: true) } == nil)
    #expect(plans.keepsAwake(at: due))
    #expect(!plans.keepsAwake(at: due.addingTimeInterval(LimitContinue.awakeAfterDue)))
    #expect(plans.advance(now: due) { _ in agent() } == pane)
}

@Test func severalAgentsGoOnOneAfterAnother() throws {
    var plans = try planned()
    plans.add(PaneID(), agent: try #require(agent()), now: now)
    let first = plans.advance(now: due) { _ in agent() }
    #expect(first != nil)
    #expect(plans.advance(now: due.addingTimeInterval(1)) { _ in agent() } == nil)
    let second = plans.advance(now: due.addingTimeInterval(LimitContinue.spacing)) { _ in agent() }
    #expect(second != nil && second != first)
}

@Test func onlyContinueMayGoToAFailedAgentAndTheQueueDoesNot() {
    #expect(PromptRule.continueProblem(in: situation()) == nil)
    #expect(PromptRule.continueProblem(in: situation(.ready)) != nil)
    #expect(PromptRule.continueProblem(in: situation(unsent: true)) != nil)
    var queue = PromptQueue()
    _ = queue.add("next", claudeReady: false)
    queue.resume(now: now, readyToSend: false)
    #expect(queue.sendNow(situation: situation(), now: now) == .none)
    #expect(queue.advance(now: due, situation: situation()) == .none)
}
