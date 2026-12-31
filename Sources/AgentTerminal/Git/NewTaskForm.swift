import AgentCore
import SwiftUI

/// Write what you want, press Command+Return. Everything else has a good default and stays small.
struct NewTaskForm: View {
    @ObservedObject var model: NewTaskFormModel
    let onStart: (NewTaskDraft) -> Void
    let onCancel: () -> Void

    @State private var task = ""
    /// Empty while the name follows the task.
    @State private var ownName: String?
    @State private var startFrom = NewTaskStart.currentCommit
    @State private var hideWorktrees = true
    @State private var when = NewTaskWhen.now
    @State private var afterTaskIDs: Set<UUID> = []
    @State private var writesGoal = false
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
        .background(Color(DashboardLook.sheet))
        .onAppear {
            fillFromEditedTask()
            focus = .task
        }
    }

    // MARK: Parts

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if task.isEmpty {
                Text("What should the agent do?")
                    .foregroundStyle(Color(Theme.mutedText))
                    .padding(.leading, Self.editorInset)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $task)
                .foregroundStyle(Color(DashboardLook.bright))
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

    /// When and from where, in one place.
    private var startMenu: some View {
        ChipMenu(label: "Start", value: startText, symbol: "play") {
            Toggle(isGit ? "Now, from \(project?.branchName ?? "")" : "Now", isOn: startsNow(.currentCommit))
            if isGit { Toggle("Now, from the latest on the remote", isOn: startsNow(.latestFromRemote)) }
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
            if let problem {
                Text(problem).foregroundStyle(Color(Theme.statusPermission))
            } else {
                Text(hint).foregroundStyle(Color(Theme.mutedText))
            }
            if project?.showHideWorktrees == true {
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
            if isGit {
                Image(systemName: "arrow.triangle.branch")
                    .foregroundStyle(Color(Theme.mutedText))
                    .accessibilityHidden(true)
                TextField("Branch name", text: Binding(get: { name }, set: { if $0 != name { ownName = $0 } }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(DashboardLook.codeText))
                    .help("The name of the branch and of the agent. Click to change it.")
                    .accessibilityLabel("Branch name")
            }
            Spacer(minLength: 12)
            Button("Cancel", action: onCancel)
                .buttonStyle(DashboardButtonStyle(kind: .quiet))
                .keyboardShortcut(.cancelAction)
            Button("\(startTitle)  ⌘↩", action: submit)
                .buttonStyle(DashboardButtonStyle(kind: .accent))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canStart)
        }
        .font(.system(size: 12))
    }

    // MARK: Values

    private var project: NewTaskProject? { model.project }

    private var isGit: Bool { project?.isGit == true }

    private var name: String {
        ownName ?? WorktreeName.free(
            // A task that has not started has no folder yet, but its name is taken.
            forTask: task, existingFolders: (project?.existingFolders ?? []).union(model.waitTasks.map(\.name)),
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
        switch when {
        case .now: return startFrom == .currentCommit ? "Starts now" : "Starts now, from the remote"
        case .afterMerged: return "After \(waitNames) is merged"
        case .afterTests: return "After \(waitNames) passes tests"
        }
    }

    private var startTitle: String {
        if model.editing != nil { return "Save" }
        if when != .now { return "Add task" }
        return task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Start without a task" : "Start agent"
    }

    private var problem: String? {
        guard let project else { return "Choose a project folder." }
        guard project.isGit else { return nil }
        return project.blocked?.reason ?? WorktreeName.refusal(
            name: name, existingFolders: project.existingFolders, existingBranches: project.existingBranches
        )
    }

    private var hint: String {
        guard let project else { return "" }
        guard project.isGit else { return "This folder is not in Git, so the agent works directly in it." }
        guard when == .now else { return "Starts by itself, on its own branch. Your files stay as they are." }
        let own = "Works on its own branch. Your files stay as they are."
        guard startFrom == .currentCommit, project.uncommittedCount > 0 else { return own }
        let files = project.uncommittedCount == 1 ? "your 1 uncommitted file" : "your \(project.uncommittedCount) uncommitted files"
        return "\(own) It does not see \(files), so commit first if it needs them."
    }

    private var canStart: Bool {
        problem == nil && (when == .now || !chosenTasks.isEmpty)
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
        task = edited.text
        ownName = edited.name
        afterTaskIDs = Set(edited.start.waitsFor)
        switch edited.start {
        case .now: when = .now
        case .afterMerged: when = .afterMerged
        case .afterTests: when = .afterTests
        }
    }

    private func submit() {
        guard canStart, let project else { return }
        let goal = (writesGoal ? model.newGoal : model.goalChoice).trimmingCharacters(in: .whitespacesAndNewlines)
        onStart(NewTaskDraft(
            task: task, name: name, startFrom: startFrom, hideWorktrees: hideWorktrees && project.showHideWorktrees,
            projectPath: project.id, goal: goal.isEmpty ? nil : goal, when: when,
            afterTaskIDs: chosenTasks.map(\.id), isGit: project.isGit
        ))
    }
}

/// A small choice that reads as a value, not as a form row.
private struct ChipMenu<Items: View>: View {
    let label: String
    let value: String
    let symbol: String
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Color(Theme.mutedText))
                Text(value).lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: 13))
            .foregroundStyle(Color(Theme.text))
            .modifier(ChipFace())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("\(label): \(value)")
        .help(label)
    }
}

private struct ChipFace: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(Color.white.opacity(hovering ? 0.12 : 0.07))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}
