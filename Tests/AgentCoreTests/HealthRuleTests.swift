import AgentCore
import Foundation
import Testing

private let t0 = Date(timeIntervalSince1970: 10_000)

private func minutes(_ count: Double) -> Date {
    t0.addingTimeInterval(count * 60)
}

private func workingNote(_ rule: HealthRule, at time: Date) -> HealthNote? {
    rule.note(status: .working, now: time)
}

@Test func quietAfterFiveMinutes() {
    var rule = HealthRule()
    rule.event(at: t0)
    #expect(workingNote(rule, at: minutes(4.9)) == nil)
    let note = workingNote(rule, at: minutes(6))
    #expect(note?.kind == .quiet)
    #expect(note?.text == "Quiet for 6 minutes")
}

@Test func quietNotWhenWaiting() {
    var rule = HealthRule()
    rule.event(at: t0)
    #expect(rule.note(status: .waitingPermission, now: minutes(6)) == nil)
    #expect(rule.note(status: .askingQuestion, now: minutes(6)) == nil)
}

@Test func quietNotWhenAToolIsRunning() {
    var rule = HealthRule()
    rule.event(at: t0)
    rule.toolStarted(tool: "Read", command: nil, background: false, at: minutes(1))
    #expect(workingNote(rule, at: minutes(7)) == nil)
}

@Test func quietNotWhenAHelperIsRunning() {
    var rule = HealthRule()
    rule.event(at: t0)
    rule.helperStarted(at: minutes(1))
    #expect(workingNote(rule, at: minutes(7)) == nil)
}

@Test func commandRunningFiveMinutes() {
    var rule = HealthRule()
    rule.toolStarted(tool: "Bash", command: "npm run build", background: false, at: t0)
    #expect(workingNote(rule, at: minutes(4.9)) == nil)
    let note = workingNote(rule, at: minutes(7))
    #expect(note?.kind == .longCommand)
    #expect(note?.text == "`npm run build` has run for 7 minutes")
}

@Test func commandNotWhenBackground() {
    var rule = HealthRule()
    rule.toolStarted(tool: "Bash", command: "npm run dev", background: true, at: t0)
    #expect(workingNote(rule, at: minutes(7)) == nil)
}

@Test func sameErrorThreeTimes() {
    var rule = HealthRule()
    rule.toolFailed(tool: "Bash", error: "Cannot find module session\n    at foo", at: t0)
    rule.toolFailed(tool: "Bash", error: "Cannot find module session", at: minutes(1))
    #expect(workingNote(rule, at: minutes(1)) == nil)
    rule.toolFailed(tool: "Bash", error: "Cannot find module session", at: minutes(2))
    let note = workingNote(rule, at: minutes(2))
    #expect(note?.kind == .sameError)
    #expect(note?.text == "The same error 3 times in a row")
}

@Test func sameErrorNotWhenInterrupted() {
    var rule = HealthRule()
    rule.toolFailed(tool: "Bash", error: "boom", at: t0)
    rule.toolFailed(tool: "Bash", error: "boom", at: minutes(1))
    rule.toolFailed(tool: "Bash", error: "boom", at: minutes(2))
    rule.interrupted(at: minutes(2))
    #expect(rule.note(status: .ready, now: minutes(2)) == nil)
    #expect(workingNote(rule, at: minutes(2)) == nil)
}

@Test func sameErrorWithOtherNumbers() {
    var rule = HealthRule()
    rule.toolFailed(tool: "Bash", error: "failed in 9.1s", at: t0)
    rule.toolFailed(tool: "Bash", error: "failed in 8.7s", at: minutes(1))
    rule.toolFailed(tool: "Bash", error: "failed in 10.2s", at: minutes(2))
    #expect(workingNote(rule, at: minutes(2))?.kind == .sameError)
}

@Test func successResetsTheCount() {
    var rule = HealthRule()
    rule.toolFailed(tool: "Bash", error: "boom", at: t0)
    rule.toolFailed(tool: "Bash", error: "boom", at: minutes(1))
    rule.toolEnded(tool: "Bash", at: minutes(1.5))
    rule.toolFailed(tool: "Bash", error: "boom", at: minutes(2))
    rule.toolFailed(tool: "Bash", error: "boom", at: minutes(3))
    #expect(workingNote(rule, at: minutes(3)) == nil)
    rule.toolFailed(tool: "Bash", error: "boom", at: minutes(4))
    #expect(workingNote(rule, at: minutes(4))?.kind == .sameError)
}

@Test func stopFailureKinds() {
    var rule = HealthRule()
    rule.failed(kind: "rate_limit", at: t0)
    #expect(rule.note(status: .failed, now: t0)?.text == "Usage limit reached")
    rule.failed(kind: "authentication_failed", at: t0)
    #expect(rule.note(status: .failed, now: t0)?.text == "Not signed in")
    rule.failed(kind: "server_error", at: t0)
    #expect(rule.note(status: .failed, now: t0)?.text == "Claude's servers had a problem")
    rule.failed(kind: "billing_error", at: t0)
    #expect(rule.note(status: .failed, now: t0)?.text == "Claude stopped with an error")
    rule.failed(kind: nil, at: t0)
    #expect(rule.note(status: .failed, now: t0)?.text == "Claude stopped with an error")
}

@Test func sleepResetsTheClock() {
    var rule = HealthRule()
    rule.event(at: t0)
    rule.toolStarted(tool: "Bash", command: "npm run build", background: false, at: t0)
    #expect(workingNote(rule, at: minutes(7))?.kind == .longCommand)
    rule.woke(at: minutes(20))
    #expect(workingNote(rule, at: minutes(24)) == nil)
    #expect(workingNote(rule, at: minutes(25))?.kind == .longCommand)

    var quiet = HealthRule()
    quiet.event(at: t0)
    quiet.woke(at: minutes(20))
    #expect(workingNote(quiet, at: minutes(24.9)) == nil)
    #expect(workingNote(quiet, at: minutes(26))?.kind == .quiet)
}

@Test func oneNotificationPerTurn() {
    var rule = HealthRule()
    rule.turnStarted(at: t0)
    rule.event(at: t0)
    let first = rule.notification(status: .working, now: minutes(6), looking: false)
    #expect(first?.kind == .quiet)
    #expect(rule.notification(status: .working, now: minutes(7), looking: false) == nil)

    rule.turnStarted(at: minutes(8))
    rule.event(at: minutes(8))
    #expect(rule.notification(status: .working, now: minutes(14), looking: false)?.kind == .quiet)

    var looking = HealthRule()
    looking.event(at: t0)
    #expect(looking.notification(status: .working, now: minutes(6), looking: true) == nil)

    var failed = HealthRule()
    failed.failed(kind: "rate_limit", at: t0)
    #expect(failed.note(status: .failed, now: t0)?.kind == .usageLimit)
    #expect(failed.notification(status: .failed, now: t0, looking: false) == nil)
}

@Test func noteDisappears() {
    var quiet = HealthRule()
    quiet.event(at: t0)
    #expect(workingNote(quiet, at: minutes(6))?.kind == .quiet)
    quiet.event(at: minutes(6))
    #expect(workingNote(quiet, at: minutes(6)) == nil)

    var command = HealthRule()
    command.toolStarted(tool: "Bash", command: "npm test", background: false, at: t0)
    #expect(workingNote(command, at: minutes(6))?.kind == .longCommand)
    command.toolEnded(tool: "Bash", at: minutes(6))
    #expect(workingNote(command, at: minutes(6)) == nil)

    var errors = HealthRule()
    errors.toolFailed(tool: "Bash", error: "boom", at: t0)
    errors.toolFailed(tool: "Bash", error: "boom", at: minutes(1))
    errors.toolFailed(tool: "Bash", error: "boom", at: minutes(2))
    #expect(workingNote(errors, at: minutes(2))?.kind == .sameError)
    errors.toolEnded(tool: "Bash", at: minutes(3))
    #expect(workingNote(errors, at: minutes(3)) == nil)

    var failed = HealthRule()
    failed.failed(kind: "server_error", at: t0)
    #expect(failed.note(status: .failed, now: t0) != nil)
    failed.turnStarted(at: minutes(1))
    #expect(failed.note(status: .working, now: minutes(1)) == nil)
}

@Test func limitsAreNamedConstants() {
    #expect(HealthRule.quietAfter == 5 * 60)
    #expect(HealthRule.commandAfter == 5 * 60)
    #expect(HealthRule.sameErrorLimit == 3)
}

@Test func parallelCommandsKeepTheLongOne() {
    var rule = HealthRule()
    rule.toolStarted(id: "1", tool: "Bash", command: "npm run build", background: false, at: t0)
    rule.toolStarted(id: "2", tool: "Bash", command: "ls", background: false, at: minutes(1))
    rule.toolEnded(id: "2", tool: "Bash", at: minutes(1))
    #expect(workingNote(rule, at: minutes(6))?.text == "`npm run build` has run for 6 minutes")
}
