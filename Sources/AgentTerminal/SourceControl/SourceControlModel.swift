import AgentCore
import Foundation

/// What the Changes page shows about the repository. Only its controller writes here.
@MainActor
final class SourceControlModel: ObservableObject {
    @Published var status = GitStatus.unknown
    @Published var sync: SyncStep?
    @Published var commits: [CommitEntry] = []
    @Published var branches: [String] = []
    @Published var message = ""
    /// What runs now, such as "Pushing…". One thing at a time.
    @Published var busy: String?
    @Published var problem: String?
    @Published var isAgentWorking = false
    /// What the app offers next for this branch, such as a pull request.
    @Published var nextStep: BranchAction?
    @Published var selected = ReviewScope.notCommitted
    @Published var showsCommits = false
    /// Counts up when the list should get the keyboard.
    @Published var focusRequests = 0
    /// Counts up when the message should get it.
    @Published var messageRequests = 0

    var changes: ChangeList { status.changes }
    var rule: CommitRule { CommitRule.find(changes, message: message, branch: status.branch) }
    var showsComposer: Bool { !changes.isEmpty || !message.isEmpty }

    var sections: [ChangeSection] {
        [
            ChangeSection(kind: .conflicts, files: changes.conflicts),
            ChangeSection(kind: .staged, files: changes.staged),
            ChangeSection(kind: .unstaged, files: changes.unstaged),
        ].filter { !$0.files.isEmpty }
    }

    var items: [ChangeItem] { sections.flatMap(\.items) }
    var selectedItem: ChangeItem? { items.first { $0.scope == selected } }
}

struct ChangeSection: Identifiable {
    enum Kind { case conflicts, staged, unstaged }

    let kind: Kind
    let files: [ChangedFile]

    var id: Kind { kind }
    var items: [ChangeItem] { files.map { ChangeItem(kind: kind, file: $0) } }

    var title: String {
        switch kind {
        case .conflicts: return "Conflicts"
        case .staged: return "Staged"
        case .unstaged: return "Changes"
        }
    }
}

struct ChangeItem: Identifiable {
    let kind: ChangeSection.Kind
    let file: ChangedFile

    var id: ReviewScope { scope }

    var scope: ReviewScope {
        switch kind {
        case .conflicts: return .conflict(file.path)
        case .staged: return .staged(file.path)
        case .unstaged: return .unstaged(file.path)
        }
    }

    /// Staging a file with a conflict tells Git that it is solved.
    var stageTitle: String {
        switch kind {
        case .conflicts: return "Mark as solved"
        case .staged: return "Unstage"
        case .unstaged: return "Stage"
        }
    }
}

struct SourceControlActions {
    var select: (ReviewScope) -> Void = { _ in }
    var focusDiff: () -> Void = {}
    /// Back to the terminal.
    var leave: () -> Void = {}
    var toggleStage: ([ChangeItem]) -> Void = { _ in }
    var discard: ([ChangeItem]) -> Void = { _ in }
    var commit: () -> Void = {}
    var undo: (CommitEntry) -> Void = { _ in }
    var sync: () -> Void = {}
    var fetch: () -> Void = {}
    var switchBranch: (String) -> Void = { _ in }
    var newBranch: () -> Void = {}
    var next: (BranchAction) -> Void = { _ in }
    var open: (ChangedFile) -> Void = { _ in }
    var reveal: (ChangedFile) -> Void = { _ in }
    var copyPath: (ChangedFile) -> Void = { _ in }
}
