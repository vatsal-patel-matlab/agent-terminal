import AgentCore
import AppKit
import SwiftUI

enum NewTaskStart: String, CaseIterable {
    case currentCommit = "Current commit"
    case latestFromRemote = "Latest from remote"
}

enum NewTaskBlock: Equatable {
    case notGitFolder
    case noCommitYet
    case claudeNotConnected

    var reason: String {
        switch self {
        case .notGitFolder: return "This is not a Git folder."
        case .noCommitYet: return "This repository has no commit yet."
        case .claudeNotConnected: return "Claude Code is not connected."
        }
    }
}

struct NewTaskDraft {
    var task: String
    var name: String
    var start: NewTaskStart
    var hideWorktrees: Bool
}

/// Sheet for a new agent task. Parent starts the tab; this view only collects the fields.
@MainActor
final class NewTaskSheet: NSObject {
    private var sheet: NSWindow?
    private weak var parent: NSWindow?

    func present(
        on window: NSWindow,
        repositoryName: String,
        branchName: String,
        uncommittedCount: Int,
        showHideWorktrees: Bool,
        blocked: NewTaskBlock?,
        existingFolders: Set<String>,
        existingBranches: Set<String>,
        onStart: @escaping (NewTaskDraft) -> Void,
        onCancel: @escaping () -> Void
    ) {
        close()
        parent = window
        let root = NewTaskForm(
            repositoryName: repositoryName,
            branchName: branchName,
            uncommittedCount: uncommittedCount,
            showHideWorktrees: showHideWorktrees,
            blocked: blocked,
            existingFolders: existingFolders,
            existingBranches: existingBranches,
            onStart: { [weak self] draft in
                self?.close()
                onStart(draft)
            },
            onCancel: { [weak self] in
                self?.close()
                onCancel()
            }
        )
        let hosting = NSHostingController(rootView: root)
        let sheet = NSWindow(contentViewController: hosting)
        sheet.styleMask = [.titled]
        self.sheet = sheet
        window.beginSheet(sheet)
    }

    func close() {
        guard let sheet, let parent else { return }
        parent.endSheet(sheet)
        self.sheet = nil
    }
}

private struct NewTaskForm: View {
    let repositoryName: String
    let branchName: String
    let uncommittedCount: Int
    let showHideWorktrees: Bool
    let blocked: NewTaskBlock?
    let existingFolders: Set<String>
    let existingBranches: Set<String>
    let onStart: (NewTaskDraft) -> Void
    let onCancel: () -> Void

    @State private var task = ""
    @State private var name = WorktreeName.fromTask("")
    @State private var nameEdited = false
    @State private var start = NewTaskStart.currentCommit
    @State private var hideWorktrees = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("New agent task").font(.system(size: 13, weight: .medium)).foregroundStyle(Color(nsColor: Theme.text))
                Spacer()
                Text(repositoryName).font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.mutedText))
            }
            Text("What should Claude do?").font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.mutedText))
            TextEditor(text: $task)
                .font(.system(size: 12))
                .frame(height: 72)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: Theme.hover))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).stroke(Color(nsColor: Theme.hairline)))
                .onChange(of: task) { _, value in
                    if !nameEdited { name = WorktreeName.fromTask(value) }
                }
            HStack {
                Text("Name").font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.mutedText)).frame(width: 44, alignment: .leading)
                TextField("name", text: Binding(
                    get: { name },
                    set: { name = $0; nameEdited = true }
                ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            HStack {
                Text("Start").font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.mutedText)).frame(width: 44, alignment: .leading)
                Picker("Start", selection: $start) {
                    Text("Current commit (\(branchName))").tag(NewTaskStart.currentCommit)
                    Text("Latest from remote").tag(NewTaskStart.latestFromRemote)
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            Text(detail)
                .fixedSize(horizontal: false, vertical: true)
                .font(.system(size: 11))
                .foregroundStyle(Color(nsColor: Theme.mutedText))
            if showHideWorktrees {
                Toggle("Hide worktree folders from Git status", isOn: $hideWorktrees)
                    .font(.system(size: 11))
                    .toggleStyle(.checkbox)
            }
            if let blocked {
                Text(blocked.reason).font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.statusPermission))
            } else if let refusal {
                Text(refusal).font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.statusPermission))
            }
            Spacer()
            HStack {
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Start  ⌘⏎") { startTask() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canStart)
                    .tint(Color(nsColor: Theme.accent))
            }
        }
        .padding(20)
        .frame(width: 480)
        .frame(minHeight: 340)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: Theme.window))
    }

    private var refusal: String? {
        WorktreeName.refusal(name: name, existingFolders: existingFolders, existingBranches: existingBranches)
    }

    private var canStart: Bool {
        blocked == nil && WorktreeName.isAllowed(name) && refusal == nil
    }

    private var detail: String {
        let files = uncommittedCount == 1 ? "1 uncommitted file" : "\(uncommittedCount) uncommitted files"
        return "Creates branch \(WorktreeName.branchName(for: name)) in its own folder. \(files) on \(branchName) are not included."
    }

    private func startTask() {
        guard canStart else { return }
        onStart(NewTaskDraft(task: task, name: name, start: start, hideWorktrees: hideWorktrees && showHideWorktrees))
    }
}
