import Foundation

/// Git and agent facts for one task that another task waits for.
public struct PredecessorFacts: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var present: Bool
    public var state: TaskState?
    public var mergedInApp: Bool
    /// Nil when Git did not answer.
    public var commitsInTarget: Bool?
    public var agentStatus: AgentStatus?
    /// The last turn ended by itself. Looking at the tab turns Done into Ready, and that changes nothing here.
    public var finishedLastTurn: Bool
    public var lastMessage: String?
    /// Nil when Git did not answer.
    public var worktreeClean: Bool?
    public var commit: String?
    public var branch: String?
    public var gitError: Bool
    /// The commit the last test run belonged to.
    public var testedCommit: String?
    public var testsPassed: Bool?

    public init(
        id: UUID,
        name: String,
        present: Bool = true,
        state: TaskState? = nil,
        mergedInApp: Bool = false,
        commitsInTarget: Bool? = false,
        agentStatus: AgentStatus? = nil,
        finishedLastTurn: Bool = false,
        lastMessage: String? = nil,
        worktreeClean: Bool? = true,
        commit: String? = nil,
        branch: String? = nil,
        gitError: Bool = false,
        testedCommit: String? = nil,
        testsPassed: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.present = present
        self.state = state
        self.mergedInApp = mergedInApp
        self.commitsInTarget = commitsInTarget
        self.agentStatus = agentStatus
        self.finishedLastTurn = finishedLastTurn
        self.lastMessage = lastMessage
        self.worktreeClean = worktreeClean
        self.commit = commit
        self.branch = branch
        self.gitError = gitError
        self.testedCommit = testedCommit
        self.testsPassed = testsPassed
    }
}

public struct StartInput: Equatable, Sendable {
    public var task: AgentTask
    public var tasks: [AgentTask]
    public var predecessors: [UUID: PredecessorFacts]
    /// False after a restart until Continue.
    public var continued: Bool
    public var testCommand: String?
    public var gitError: Bool
    public var mainFolderCommit: String?
    public var anotherStarting: Bool

    public init(
        task: AgentTask,
        tasks: [AgentTask],
        predecessors: [UUID: PredecessorFacts] = [:],
        continued: Bool = true,
        testCommand: String? = nil,
        gitError: Bool = false,
        mainFolderCommit: String? = nil,
        anotherStarting: Bool = false
    ) {
        self.task = task
        self.tasks = tasks
        self.predecessors = predecessors
        self.continued = continued
        self.testCommand = testCommand
        self.gitError = gitError
        self.mainFolderCommit = mainFolderCommit
        self.anotherStarting = anotherStarting
    }
}

public enum StartFrom: Equatable, Sendable {
    case mainFolder(commit: String)
    case branch(name: String, commit: String)
}

public enum StartDecision: Equatable, Sendable {
    case start(StartFrom)
    case wait(reason: String)
    /// A is stopped or removed: Start now, or Remove.
    case ask(reason: String)
    case runTests(task: UUID, commit: String)
}

/// May this task start, from which commit, and if not, why.
public enum StartRule {
    public static let noTestCommand = "This project has no test command."
    public static let gitDidNotAnswer = "Git did not answer."
    public static let pressContinue = "Press Continue to start waiting tasks."
    public static let alreadyStarted = "This task has already started."
    public static let circleReason = "This task waits in a circle, so it does not start."
    public static let anotherStarting = "Another task is starting."

    /// Nil when "after A passes its tests" can be chosen.
    public static func passesTestsBlockedReason(testCommand: String?) -> String? {
        let trimmed = testCommand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? noTestCommand : nil
    }

    public static func decide(_ input: StartInput) -> StartDecision {
        let task = input.task
        if task.state != .waiting { return .wait(reason: alreadyStarted) }
        if !input.continued { return .wait(reason: pressContinue) }
        if TaskList(tasks: input.tasks).circleIDs().contains(task.id) {
            return .wait(reason: circleReason)
        }
        if input.anotherStarting { return .wait(reason: anotherStarting) }
        if input.gitError { return .wait(reason: gitDidNotAnswer) }
        switch task.start {
        case .now:
            return startFromMain(input)
        case .afterMerged(let ids):
            return decideMerged(ids, input)
        case .afterTests(let id):
            return decideTests(id, input)
        }
    }

    /// The first waiting task in list order that may start. Others wait their turn.
    public static func nextStart(
        tasks: [AgentTask],
        decision: (AgentTask) -> StartDecision
    ) -> (UUID, StartFrom)? {
        if tasks.contains(where: { $0.state == .starting }) { return nil }
        for task in tasks where task.state == .waiting {
            if case .start(let from) = decision(task) {
                return (task.id, from)
            }
        }
        return nil
    }

    /// Unmerged tasks whose branch this task was built on.
    public static func alsoContains(task: AgentTask, tasks: [AgentTask]) -> [String] {
        guard case .afterTests(let id) = task.start else { return [] }
        guard let other = tasks.first(where: { $0.id == id }), other.state != .merged else { return [] }
        return [other.name]
    }

    private static func startFromMain(_ input: StartInput) -> StartDecision {
        guard let commit = input.mainFolderCommit, !commit.isEmpty else {
            return .wait(reason: gitDidNotAnswer)
        }
        return .start(.mainFolder(commit: commit))
    }

    private static func decideMerged(_ ids: [UUID], _ input: StartInput) -> StartDecision {
        if ids.isEmpty { return .wait(reason: "This task waits for no other task.") }
        for id in ids {
            switch mergedReady(id, input) {
            case .ready:
                continue
            case .wait(let reason):
                return .wait(reason: reason)
            case .ask(let reason):
                return .ask(reason: reason)
            }
        }
        return startFromMain(input)
    }

    private enum Ready {
        case ready
        case wait(String)
        case ask(String)
    }

    private static func mergedReady(_ id: UUID, _ input: StartInput) -> Ready {
        guard let facts = input.predecessors[id], facts.present else {
            return .ask("A task it waits for was removed. Start now or Remove.")
        }
        if facts.state == .stopped {
            return .ask("\(facts.name) was stopped. Start now or Remove.")
        }
        if facts.gitError { return .wait(gitDidNotAnswer) }
        if facts.mergedInApp || facts.state == .merged { return .ready }
        guard let inTarget = facts.commitsInTarget else { return .wait(gitDidNotAnswer) }
        if inTarget { return .ready }
        return .wait("\(facts.name) is not merged yet.")
    }

    private static func decideTests(_ id: UUID, _ input: StartInput) -> StartDecision {
        if let blocked = passesTestsBlockedReason(testCommand: input.testCommand) {
            return .wait(reason: blocked)
        }
        guard let facts = input.predecessors[id], facts.present else {
            return .ask(reason: "A task it waits for was removed. Start now or Remove.")
        }
        if facts.state == .stopped {
            return .ask(reason: "\(facts.name) was stopped. Start now or Remove.")
        }
        if facts.gitError { return .wait(reason: gitDidNotAnswer) }
        if QueueText.endsWithQuestion(facts.lastMessage) {
            return .wait(reason: "\(facts.name) asked a question, so it is not done.")
        }
        if facts.agentStatus != .done, !(facts.agentStatus == .ready && facts.finishedLastTurn) {
            return .wait(reason: "\(facts.name) is not done.")
        }
        guard let clean = facts.worktreeClean else { return .wait(reason: gitDidNotAnswer) }
        if !clean { return .wait(reason: "\(facts.name) has uncommitted work") }
        guard let commit = facts.commit, !commit.isEmpty else { return .wait(reason: gitDidNotAnswer) }
        if facts.testedCommit != commit {
            return .runTests(task: id, commit: commit)
        }
        if facts.testsPassed != true {
            return .wait(reason: "The tests of \(facts.name) failed")
        }
        guard let branch = facts.branch, !branch.isEmpty else { return .wait(reason: gitDidNotAnswer) }
        return .start(.branch(name: branch, commit: commit))
    }
}
