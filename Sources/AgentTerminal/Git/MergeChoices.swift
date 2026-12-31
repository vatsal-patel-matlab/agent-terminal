import AgentCore
import SwiftUI

/// Runs the project's tests in the worktree before the merge.
struct MergeTestsArea: View {
    private static let outputHeight: CGFloat = 110

    @ObservedObject var model: MergeFormModel
    let onRun: (String) -> Void
    let onStop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Tests").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(Theme.text))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                status
            }
            Text("Runs this command in the worktree, to see that the branch works. You can also merge without it.")
                .font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                commandField
                if model.testsRunning {
                    Button("Stop", action: onStop).buttonStyle(DashboardButtonStyle(kind: .filled))
                } else {
                    Button("Run tests") { onRun(model.testsCommand) }
                        .buttonStyle(DashboardButtonStyle(kind: .filled))
                        .disabled(model.testsCommand.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if !model.testsOutput.isEmpty { output }
        }
    }

    @ViewBuilder private var status: some View {
        if model.testsRunning {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Running…")
            }
            .font(.system(size: 12)).foregroundStyle(Color(Theme.statusWorking))
        } else if let check = model.testsCheck {
            Label(check.detail, systemImage: model.testsPassed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(Color(model.testsPassed ? Theme.statusDone : Theme.statusPermission))
        }
    }

    private var commandField: some View {
        TextField("For example: swift test", text: $model.testsCommand)
            .textFieldStyle(.plain)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Color(Theme.text))
            .disabled(model.testsRunning)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color(Theme.window))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay { RoundedRectangle(cornerRadius: Theme.controlRadius).stroke(Color(Theme.hairline), lineWidth: 1) }
            .accessibilityLabel("Test command")
    }

    private var output: some View {
        ScrollView {
            Text(model.testsOutput)
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(Theme.codeText))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .defaultScrollAnchor(.bottom)
        .frame(height: Self.outputHeight)
        .background(Color(Theme.window))
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
        .accessibilityLabel("Test output")
    }
}

/// What happens to the worktree after the merge. It stays in view, because it can delete files.
struct MergeRemovalChoice: View {
    @ObservedObject var model: MergeFormModel

    /// In a low window the checks need room too.
    private var filesHeight: CGFloat { min(96, model.maxHeight * 0.14) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $model.removeWorktree) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13)).foregroundStyle(Color(Theme.text))
                    Text(explanation).font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 4)
            }
            .toggleStyle(.checkbox)
            .disabled(model.filesToDelete == nil)
            if model.removeWorktree, let files = model.filesToDelete, !files.isEmpty { warning(files) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: String {
        model.openTabs.isEmpty
            ? "Delete the worktree and its branch after the merge"
            : "Also close its \(model.openTabs.count == 1 ? "tab" : "tabs"), and delete the worktree and its branch"
    }

    private var explanation: String {
        if model.filesToDelete == nil { return "Not possible now: Git did not say which files would be lost." }
        if model.removeWorktree, !model.openTabs.isEmpty {
            return "Closes \(model.openTabs.joined(separator: ", ")) after the merge. The conversation ends. The merged commits stay."
        }
        return model.removeWorktree
            ? "The merged commits stay. Only the extra folder and its branch go."
            : "The folder and its branch stay. You can remove them later."
    }

    private func warning(_ files: [String]) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "trash.fill").font(.system(size: 11)).frame(height: 15).accessibilityHidden(true)
            FittingScroll(maxHeight: filesHeight) {
                Text(RemovalRule.ignoredWarning(files))
                    .font(.system(size: 12)).lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(Color(Theme.statusPermission))
        .padding(10)
        .background(Color(Theme.statusPermission).opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
    }
}
