import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

@Test func timeLimitStopsGitAndItsChildren() async throws {
    let repo = try await PracticeRepository()
    try repo.hook("pre-commit", "sleep 300")
    try repo.write("a.txt", "x\n")
    let started = Date()
    let result = await GitRunner.shared.run(["commit", "-qam", "x"], in: repo.main, reading: false, timeout: 0.5)
    #expect(result.timedOut)
    // Far below the 300 seconds, and enough for a busy build machine.
    #expect(Date().timeIntervalSince(started) < 100)
}

@Test func readingTakesNoLock() async throws {
    let repo = try await PracticeRepository()
    try repo.write(".git/index.lock", "")
    #expect(await GitRunner.shared.status(in: repo.main).kind == .ready)
}

@Test func largeOutputIsCut() async throws {
    let repo = try await PracticeRepository()
    try repo.write("big.txt", String(repeating: "0123456789\n", count: 1_100_000))
    try await repo.commit("big")
    let result = await GitRunner.shared.run(["show", "HEAD:big.txt"], in: repo.main, reading: true)
    #expect(result.truncated)
    #expect(result.stdout.count == GitLimits.maxOutputBytes)
}

@Test func testResultAndLeftoverChild() async throws {
    let runner = await TestRunner(shell: "/bin/sh")
    let started = Date()
    let passed = try #require(await runner.run(command: "sleep 300 & echo hi", in: "/tmp"))
    #expect(passed.passed && passed.output.contains("hi"))
    #expect(Date().timeIntervalSince(started) < 100)
    #expect(await runner.run(command: "false", in: "/tmp")?.passed == false)
}

@Test func stopEndsTheTests() async throws {
    let runner = await TestRunner(shell: "/bin/sh")
    async let run = runner.run(command: "sleep 20; echo end", in: "/tmp")
    while await !runner.running { try await Task.sleep(for: .milliseconds(10)) }
    await runner.stop()
    let result = try #require(await run)
    #expect(result.stopped && !result.passed && !result.output.contains("end"))
}
