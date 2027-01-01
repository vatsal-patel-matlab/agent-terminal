import AgentCore
import Foundation
import Testing

private let now = Date(timeIntervalSince1970: 1_767_096_305)

@Suite struct TaskFileTests {
@Test func savesAndLoads() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent(TaskFile.fileName)
    let first = AgentTask(
        text: "Add a login page", projectFolder: "/tmp/shop", name: "login-page",
        goal: "Spring launch", start: .now, state: .waiting
    )
    let second = AgentTask(
        text: "Add tests", projectFolder: "/tmp/shop", name: "add-tests",
        goal: "Spring launch", start: .afterMerged([first.id]), state: .waiting
    )
    let file = TaskFile(path: path, now: now)
    try file.save([first, second])
    let loaded = file.load()
    #expect(loaded.report == nil)
    #expect(loaded.list.tasks.count == 2)
    #expect(loaded.list.task(first.id)?.text == first.text)
    #expect(loaded.list.task(first.id)?.name == first.name)
    #expect(loaded.list.task(first.id)?.goal == "Spring launch")
    #expect(loaded.list.task(second.id)?.start == .afterMerged([first.id]))
    #expect(loaded.list.task(first.id)?.pane == nil)
    let object = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any]
    #expect(object?["version"] as? Int == TaskFile.currentVersion)
    let raw = try #require(object?["tasks"] as? [[String: Any]])
    #expect(raw[0]["pane"] == nil)
    #expect(raw[0]["activity"] == nil)
    #expect(raw[0]["lastMessage"] == nil)
    #expect(raw[0]["handoff"] == nil)
}

@Test func brokenFileIsKept() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent(TaskFile.fileName)
    let original = Data("{not json".utf8)
    try original.write(to: path)
    let loaded = TaskFile(path: path, now: now).load()
    #expect(loaded.list.tasks.isEmpty)
    #expect(loaded.report?.kind == .broken)
    let keptName = try #require(loaded.report?.keptName)
    let kept = folder.appendingPathComponent(keptName)
    #expect(try Data(contentsOf: kept) == original)
    #expect(!FileManager.default.fileExists(atPath: path.path))
}

@Test func oneBadTaskIsSkipped() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent(TaskFile.fileName)
    let good = UUID()
    let json = """
        {"version":1,"tasks":[
          {"id":"\(good.uuidString)","text":"Keep me","projectFolder":"/tmp/shop","name":"keep-me","start":{"kind":"now"},"state":"waiting"},
          {"id":"not-a-uuid","text":"Broken"}
        ]}
        """
    try Data(json.utf8).write(to: path)
    let loaded = TaskFile(path: path, now: now).load()
    #expect(loaded.list.tasks.count == 1)
    #expect(loaded.list.task(good)?.name == "keep-me")
    #expect(loaded.report?.kind == .skippedTasks(1))
}

@Test func newerVersionIsNotTouched() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent(TaskFile.fileName)
    let original = Data("{\"version\":99,\"tasks\":[{\"id\":\"keep\"}]}".utf8)
    try original.write(to: path)
    let loaded = TaskFile(path: path, now: now).load()
    #expect(loaded.list.tasks.isEmpty)
    #expect(loaded.report?.kind == .newerVersion)
    let keptName = try #require(loaded.report?.keptName)
    #expect(try Data(contentsOf: folder.appendingPathComponent(keptName)) == original)
}

@Test func fileIsPrivate() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent(TaskFile.fileName)
    try TaskFile(path: path, now: now).save([
        AgentTask(text: "One", projectFolder: "/tmp/shop", name: "one"),
    ])
    let mode = try FileManager.default.attributesOfItem(atPath: path.path)[.posixPermissions] as? NSNumber
    #expect(mode?.intValue == 0o600)
}

@Test func nothingStartsAfterARestart() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent(TaskFile.fileName)
    let waiting = AgentTask(text: "Wait", projectFolder: "/tmp/shop", name: "wait-one", state: .waiting)
    try TaskFile(path: path, now: now).save([waiting])
    var loaded = TaskFile(path: path, now: now).load().list
    #expect(loaded.continueAfterRestart == false)
    #expect(loaded.beginStarting(waiting.id) == false)
    let decision = StartRule.decide(StartInput(
        task: waiting, tasks: [waiting], continued: loaded.continueAfterRestart,
        mainFolderCommit: "abc1234"
    ))
    #expect(decision == .wait(reason: StartRule.pressContinue))
    loaded.allowContinue()
    #expect(loaded.beginStarting(waiting.id) == true)
}

@Test func runningBecomesStopped() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent(TaskFile.fileName)
    let running = AgentTask(
        text: "Run", projectFolder: "/tmp/shop", name: "run-one",
        state: .running, pane: PaneID()
    )
    try TaskFile(path: path, now: now).save([running])
    let loaded = TaskFile(path: path, now: now).load().list
    let task = try #require(loaded.task(running.id))
    #expect(task.state == .stopped)
    #expect(task.pane == nil)
    #expect(task.stoppedReason == TaskFile.restartStopReason)
}

@Test func sameTaskNeverStartsTwice() {
    var list = TaskList()
    let task = AgentTask(text: "One", projectFolder: "/tmp/shop", name: "one")
    list.add(task)
    #expect(list.beginStarting(task.id) == true)
    #expect(list.beginStarting(task.id) == false)
    list.add(task)
    #expect(list.tasks.count == 1)
}

@Test func emptyGoalDisappears() {
    var list = TaskList()
    let task = AgentTask(text: "One", projectFolder: "/tmp/shop", name: "one", goal: "Spring launch")
    list.add(task)
    #expect(list.goals == ["Spring launch"])
    var changed = task
    changed.goal = "  "
    list.update(changed)
    #expect(list.goals.isEmpty)
    let two = AgentTask(text: "Two", projectFolder: "/tmp/shop", name: "two", goal: "Spring launch")
    list.add(two)
    #expect(list.goals == ["Spring launch"])
    list.remove(two.id)
    #expect(list.goals.isEmpty)
}
}

private func uniqueFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("agent-terminal-tasks-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func theWorktreeChoiceIsKept() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("worktree-choice-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent(TaskFile.fileName)
    let file = TaskFile(path: path, now: Date(timeIntervalSince1970: 0))
    let plain = AgentTask(text: "One", projectFolder: "/tmp/shop", usesWorktree: false, name: "one")
    try file.save([plain, AgentTask(text: "Two", projectFolder: "/tmp/shop", name: "two")])
    #expect(file.load().list.tasks.map(\.worktreePath) == ["/tmp/shop", "/tmp/shop/.claude/worktrees/two"])

    // A file from before the choice.
    let old = #"{"version":1,"tasks":[{"id":"\#(UUID().uuidString)","text":"x","projectFolder":"/p","name":"n","state":"waiting"}]}"#
    try Data(old.utf8).write(to: path)
    #expect(file.load().list.tasks.map(\.usesWorktree) == [true])
}

@Test func aTaskThatOthersWaitForIsKnown() {
    let first = AgentTask(text: "One", projectFolder: "/p", name: "one")
    let second = AgentTask(text: "Two", projectFolder: "/p", name: "two", start: .afterMerged([first.id]))
    let list = TaskList(tasks: [first, second])
    #expect(list.isWaitedFor(first.id) && !list.isWaitedFor(second.id))
}

@Test func theClaudeAccountIsKept() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = TaskFile(path: folder.appendingPathComponent(TaskFile.fileName), now: Date(timeIntervalSince1970: 0))
    let own = AgentTask(text: "One", projectFolder: "/p", name: "one", claudeFolder: "/Users/me/.claude-b")
    try file.save([own, AgentTask(text: "Two", projectFolder: "/p", name: "two")])
    #expect(file.load().list.tasks.map(\.claudeFolder) == ["/Users/me/.claude-b", nil])
}
