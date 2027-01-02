import AgentCore
import AppKit
import SwiftUI

enum NewTaskStart: String, CaseIterable {
    case currentCommit = "Current commit"
    case latestFromRemote = "Latest from remote"
}

enum NewTaskWhen: Equatable {
    case now
    case afterMerged
    case afterTests
}

struct NewTaskDraft {
    var task: String
    var name: String
    var startFrom: NewTaskStart
    var hideWorktrees: Bool
    var projectPath: String = ""
    var goal: String? = nil
    var when: NewTaskWhen = .now
    var afterTaskIDs: [UUID] = []
    var isGit: Bool = true
    var usesWorktree = false
    var claude: ClaudeAccount

    func start() -> StartCondition {
        switch when {
        case .now: return .now
        case .afterMerged: return .afterMerged(afterTaskIDs)
        case .afterTests: return afterTaskIDs.first.map { .afterTests($0) } ?? .afterMerged([])
        }
    }
}

struct NewTaskProject: Equatable, Identifiable {
    var id: String
    var name: String
    var isGit: Bool
    var branchName: String
    var uncommittedCount: Int
    var showHideWorktrees: Bool
    var hasNoCommit: Bool
    var existingFolders: Set<String>
    var existingBranches: Set<String>
    var hasTestCommand: Bool
    /// An agent already works in the project folder.
    var hasAgent: Bool
}

struct NewTaskWaitOption: Equatable, Identifiable {
    var id: UUID
    var name: String
}

/// Sheet for a new agent task. Parent starts the tab; this view only collects the fields.
@MainActor
final class NewTaskSheet: NSObject {
    private var sheet: NSWindow?
    private weak var parent: NSWindow?
    private var model = NewTaskFormModel()
    private var unsent = UnsentTask()

    func present(
        on window: NSWindow,
        projects: [NewTaskProject],
        selectedProjectID: String,
        accounts: ClaudeAccounts,
        goals: [String],
        lastGoal: String?,
        waitTasks: [NewTaskWaitOption],
        editing: AgentTask? = nil,
        needsWorktree: Bool = false,
        onConnect: @escaping () -> Void,
        onChooseFolder: (() -> Void)?,
        onProjectChange: ((String) -> Void)?,
        onStart: @escaping (NewTaskDraft) -> Void,
        onCancel: @escaping () -> Void
    ) {
        close()
        parent = window
        model = NewTaskFormModel()
        model.projects = projects
        model.projectID = selectedProjectID
        var goalList = goals
        if let lastGoal, !lastGoal.isEmpty, !goalList.contains(lastGoal) {
            goalList.insert(lastGoal, at: 0)
        } else if let lastGoal, let index = goalList.firstIndex(of: lastGoal) {
            goalList.remove(at: index)
            goalList.insert(lastGoal, at: 0)
        }
        model.goals = goalList
        model.goalChoice = lastGoal ?? ""
        model.waitTasks = waitTasks
        model.editing = editing
        model.task = unsent.text(editing: editing)
        model.needsWorktree = needsWorktree
        if let editing { model.goalChoice = editing.goal }
        model.onChooseFolder = onChooseFolder
        model.onProjectChange = onProjectChange
        let root = NewTaskForm(
            model: model, accounts: accounts, onConnect: onConnect,
            onStart: { [weak self] draft in
                self?.close()
                onStart(draft)
            },
            onCancel: { [weak self] in
                self?.close()
                onCancel()
            }
        )
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: root))
        sheet.styleMask = [.titled]
        ThemedWindows.add(sheet)
        self.sheet = sheet
        window.beginSheet(sheet)
    }

    func update(project: NewTaskProject, waitTasks: [NewTaskWaitOption], goals: [String], lastGoal: String?) {
        if let index = model.projects.firstIndex(where: { $0.id == project.id }) {
            model.projects[index] = project
        } else {
            model.projects.append(project)
        }
        model.projectID = project.id
        model.waitTasks = waitTasks
        model.goals = goals
        if model.goalChoice.isEmpty { model.goalChoice = lastGoal ?? "" }
    }

    func close() {
        guard let sheet, let parent else { return }
        // Every way out of the sheet comes through here, also a start that then fails.
        unsent.keep(model.task, editing: model.editing)
        parent.endSheet(sheet)
        self.sheet = nil
    }

    /// A new task was added, so its text is no longer unsent.
    func taskWasAdded() {
        unsent.started()
    }
}

@MainActor
final class NewTaskFormModel: ObservableObject {
    @Published var task = ""
    @Published var projects: [NewTaskProject] = []
    @Published var projectID = ""
    @Published var goals: [String] = []
    @Published var goalChoice = ""
    @Published var newGoal = ""
    @Published var waitTasks: [NewTaskWaitOption] = []
    /// The waiting task that this sheet changes.
    var editing: AgentTask?
    /// Another task waits for the branch of the edited one.
    var needsWorktree = false
    var onChooseFolder: (() -> Void)?
    var onProjectChange: ((String) -> Void)?

    var project: NewTaskProject? {
        projects.first { $0.id == projectID } ?? projects.first
    }
}
