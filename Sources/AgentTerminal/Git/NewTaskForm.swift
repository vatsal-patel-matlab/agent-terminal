import AgentCore
import SwiftUI

/// Write what you want, press Command+Return. Everything else has a good default and stays small.
struct NewTaskForm: View {
    @ObservedObject var model: NewTaskFormModel
    @ObservedObject var accounts: ClaudeAccounts
    let onConnect: () -> Void
    let onStart: (NewTaskDraft) -> Void
    let onCancel: () -> Void

    /// Empty while the name follows the task.
    @State private var ownName: String?
    @State private var startFrom = NewTaskStart.currentCommit
    @State private var wantsWorktree = false
    @State private var hideWorktrees = true
    @State private var when = NewTaskWhen.now
    @State private var afterTaskIDs: Set<UUID> = []
    @State private var writesGoal = false
    /// Nil until the user picks another account here.
    @State private var claudeFolder: String?
    @FocusState private var focus: Field?

    private enum Field { case task, goal }

    private static let padding: CGFloat = 24
    /// TextEditor moves its text by this much, and the placeholder must match.
    private static let editorInset: CGFloat = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            editor
            choices.padding(.top, 16)
            notes.padding(.top, 14)
            Hairline().padding(.horizontal, -Self.padding).padding(.top, 20)
            footer.padding(.vertical, 14)
        }
        .padding(.horizontal, Self.padding)
        .padding(.top, Self.padding)
        .frame(width: 620)
        .background(Color(Theme.raised))
        .onAppear {
            fillFromEditedTask()
            focus = .task
        }
    }

    // MARK: Parts

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if model.task.isEmpty {
                Text("What should the agent do?")
                    .foregroundStyle(Color(Theme.mutedText))
                    .padding(.leading, Self.editorInset)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $model.task)
                .foregroundStyle(Color(Theme.text))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .focused($focus, equals: .task)
                .accessibilityLabel("What should the agent do?")
        }
        .font(.system(size: 17))
        .lineSpacing(4)
        .frame(height: 150)
        .padding(.leading, -Self.editorInset)
    }

    private var choices: some View {
        HStack(spacing: 8) {
            projectMenu
            if accounts.all.count > 1 { claudeMenu }
            startMenu
            if writesGoal {
                TextField("Goal, such as Spring launch", text: $model.newGoal)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($focus, equals: .goal)
                    .modifier(ChipFace())
                    .frame(maxWidth: 200)
            } else {
                goalMenu
            }
            Spacer(minLength: 0)
        }
    }

    private var projectMenu: some View {
        ChipMenu(label: "Project", value: project?.name ?? "Choose a folder", symbol: "folder") {
            Picker("Project", selection: Binding(get: { project?.id ?? "" }, set: choose)) {
                ForEach(model.projects) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Button("Choose folder…") { model.onChooseFolder?() }
        }
    }

    private var claudeMenu: some View {
        ChipMenu(label: "Claude account", value: claude.name, symbol: "person.crop.circle") {
            Picker("Claude account", selection: Binding(get: { claude.id }, set: { claudeFolder = $0 })) {
                ForEach(accounts.all) { Text(accounts.title(of: $0)).tag($0.id) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    /// When and from where, in one place.
    private var startMenu: some View {
        ChipMenu(label: "Start", value: startText, symbol: "play") {
            Toggle(usesWorktree ? "Now, from \(project?.branchName ?? "")" : "Now", isOn: startsNow(.currentCommit))
            if usesWorktree { Toggle("Now, from the latest on the remote", isOn: startsNow(.latestFromRemote)) }
            if isGit, !model.waitTasks.isEmpty {
                Section("After these are merged") {
                    ForEach(model.waitTasks) { Toggle($0.name, isOn: waits(for: $0.id, .afterMerged)) }
                }
                Section(project?.hasTestCommand == true ? "After this passes its tests" : "After tests: set a test command in Merge first") {
                    if project?.hasTestCommand == true {
                        ForEach(model.waitTasks) { Toggle($0.name, isOn: waits(for: $0.id, .afterTests)) }
                    }
                }
            }
        }
    }

    private var goalMenu: some View {
        ChipMenu(label: "Goal", value: model.goalChoice.isEmpty ? "No goal" : model.goalChoice, symbol: "flag") {
            Picker("Goal", selection: $model.goalChoice) {
                Text("No goal").tag("")
                ForEach(goals, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Button("New goal…") {
                writesGoal = true
                focus = .goal
            }
        }
    }

    /// Only what you must know for this task.
    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let blocked {
                HStack(spacing: 10) {
                    Label(blocked, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color(Theme.statusPermission))
                    if problem == nil, !accounts.isConnected(claude) {
                        Button("Connect…", action: onConnect).buttonStyle(DashboardButtonStyle(kind: .filled, isSmall: true))
                    }
                }
            } else {
                Text(hint).foregroundStyle(Color(Theme.mutedText))
            }
            if isGit {
                Toggle("Work in a separate copy (Git worktree)", isOn: worktreeChoice)
                    .toggleStyle(.checkbox)
                    .foregroundStyle(Color(Theme.text))
                    .disabled(needsWorktree)
                    .help(needsWorktree ? "Another task needs the branch of this one" : "For several agents at once in one project")
            }
            if usesWorktree, project?.showHideWorktrees == true {
                Toggle("Hide the agents' folders from Git status", isOn: $hideWorktrees)
                    .toggleStyle(.checkbox)
                    .foregroundStyle(Color(Theme.mutedText))
            }
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if usesWorktree {
                Image(systemName: "arrow.triangle.branch")
                    .foregroundStyle(Color(Theme.mutedText))
                    .accessibilityHidden(true)
                TextField("Branch name", text: Binding(get: { name }, set: { if $0 != name { ownName = $0 } }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(Theme.codeText))
                    .help("The name of the branch and of the agent. Click to change it.")
                    .accessibilityLabel("Branch name")
            }
            Spacer(minLength: 12)
            Button("Cancel", action: onCancel)
                .buttonStyle(DashboardButtonStyle(kind: .quiet))
                .keyboardShortcut(.cancelAction)
            Button(action: submit) { ButtonFace(title: startTitle, shortcut: "⌘↩") }
                .buttonStyle(DashboardButtonStyle(kind: .accent))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(blocked != nil)
                .help(blocked ?? "")
                .accessibilityHint(blocked ?? "")
        }
        .font(.system(size: 12))
    }

    // MARK: Values

    private var project: NewTaskProject? { model.project }

    /// The last choice. A waiting task keeps its own, and one without any runs in plain `claude`.
    private var claude: ClaudeAccount {
        if let claudeFolder { return accounts.account(in: claudeFolder) }
        return model.editing.map { accounts.account(in: $0.claudeFolder) } ?? accounts.chosen
    }

    private var isGit: Bool { project?.isGit == true }

    /// Work that starts on the tested branch of another task cannot be in the project folder.
    private var needsWorktree: Bool { model.needsWorktree || when == .afterTests }

    private var usesWorktree: Bool { isGit && (wantsWorktree || needsWorktree) }

    private var worktreeChoice: Binding<Bool> {
        Binding(get: { usesWorktree }, set: { on in
            wantsWorktree = on
            if !on { startFrom = .currentCommit }
        })
    }

    private var name: String {
        ownName ?? WorktreeName.free(
            // A task that has not started has no folder yet, but its name is taken.
            forTask: model.task, existingFolders: (project?.existingFolders ?? []).union(model.waitTasks.map(\.name)),
            existingBranches: project?.existingBranches ?? []
        )
    }

    private var goals: [String] {
        let chosen = model.goalChoice
        return chosen.isEmpty || model.goals.contains(chosen) ? model.goals : [chosen] + model.goals
    }

    /// Only tasks that are still offered, in list order.
    private var chosenTasks: [NewTaskWaitOption] {
        when == .now ? [] : model.waitTasks.filter { afterTaskIDs.contains($0.id) }
    }

    private var waitNames: String { chosenTasks.map(\.name).joined(separator: ", ") }

    private var startText: String {
        if isMissingWaitTask { return "Choose when to start" }
        switch when {
        case .now: return startFrom == .currentCommit ? "Starts now" : "Starts now, from the remote"
        case .afterMerged: return "After \(waitNames) is merged"
        case .afterTests: return "After \(waitNames) passes tests"
        }
    }

    private var startTitle: String {
        if model.editing != nil { return "Save" }
        if when != .now { return "Add task" }
        return model.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Start without a task" : "Start agent"
    }

    private var problem: String? {
        guard let project else { return "Choose a project folder." }
        guard usesWorktree else { return nil }
        if project.hasNoCommit { return "This repository has no commit yet." }
        return WorktreeName.refusal(
            name: name, existingFolders: project.existingFolders, existingBranches: project.existingBranches
        )
    }

    private var hint: String {
        guard let project else { return "" }
        guard project.isGit else { return "This folder is not in Git, so the agent works directly in it." }
        guard usesWorktree else {
            return project.hasAgent
                ? "Another agent already works in \(project.name). Tick the box to keep their files apart."
                : "Works directly in \(project.name), on \(project.branchName). You can ask Claude for a worktree later."
        }
        guard when == .now else { return "Starts by itself, on its own branch. Your files stay as they are." }
        let own = "Works on its own branch. Your files stay as they are."
        guard startFrom == .currentCommit, project.uncommittedCount > 0 else { return own }
        let files = project.uncommittedCount == 1 ? "your 1 uncommitted file" : "your \(project.uncommittedCount) uncommitted files"
        return "\(own) It does not see \(files), so commit first if it needs them."
    }

    /// The task it should wait for was merged or removed meanwhile.
    private var isMissingWaitTask: Bool { when != .now && chosenTasks.isEmpty }

    /// Why the start button cannot be pressed.
    private var blocked: String? {
        if let problem { return problem }
        if !accounts.isConnected(claude) { return "\(claude.name) is not connected, so it cannot get a task from here." }
        return isMissingWaitTask ? "The task it waits for is not offered any more. Choose when it starts." : nil
    }

    // MARK: Changes

    private func choose(_ id: String) {
        guard id != project?.id else { return }
        model.projectID = id
        startNow(.currentCommit)
        model.onProjectChange?(id)
    }

    private func startNow(_ from: NewTaskStart) {
        when = .now
        startFrom = from
        afterTaskIDs = []
    }

    private func startsNow(_ from: NewTaskStart) -> Binding<Bool> {
        Binding(get: { when == .now && startFrom == from }, set: { _ in startNow(from) })
    }

    /// Several tasks can be merged first, but only one can be the start for its tests.
    private func waits(for id: UUID, _ condition: NewTaskWhen) -> Binding<Bool> {
        Binding(get: { when == condition && afterTaskIDs.contains(id) }, set: { on in
            if when != condition || condition == .afterTests { afterTaskIDs = [] }
            if on { afterTaskIDs.insert(id) } else { afterTaskIDs.remove(id) }
            when = afterTaskIDs.isEmpty ? .now : condition
        })
    }

    private func fillFromEditedTask() {
        guard let edited = model.editing else { return }
        ownName = edited.name
        wantsWorktree = edited.usesWorktree
        afterTaskIDs = Set(edited.start.waitsFor)
        switch edited.start {
        case .now: when = .now
        case .afterMerged: when = .afterMerged
        case .afterTests: when = .afterTests
        }
    }

    private func submit() {
        guard blocked == nil, let project else { return }
        let goal = (writesGoal ? model.newGoal : model.goalChoice).trimmingCharacters(in: .whitespacesAndNewlines)
        onStart(NewTaskDraft(
            task: model.task, name: name, startFrom: startFrom, hideWorktrees: hideWorktrees && project.showHideWorktrees,
            projectPath: project.id, goal: goal.isEmpty ? nil : goal, when: when,
            afterTaskIDs: chosenTasks.map(\.id), isGit: project.isGit, usesWorktree: usesWorktree,
            claude: claude
        ))
    }
}
