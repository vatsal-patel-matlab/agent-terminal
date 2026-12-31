import AgentCore
import SwiftUI

/// Branch, message, files and commits. It reads from top to bottom like the work itself.
struct SourceControlView: View {
    @ObservedObject var model: SourceControlModel
    let actions: SourceControlActions

    static let barHeight: CGFloat = 40
    static let messageHeight: CGFloat = 58
    static let composerHeight: CGFloat = messageHeight + 28 + 8 + 12
    static let edge: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BranchBar(model: model, actions: actions).frame(height: Self.barHeight)
            if model.showsComposer { composer }
            if let problem = model.problem { ProblemBox(text: problem) { model.problem = nil } }
            Hairline()
            ChangeListView(model: model, actions: actions)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            SubmitTextField(
                text: $model.message, label: "Commit message", focusRequests: model.messageRequests, onSubmit: actions.commit,
                onEscape: { model.focusRequests += 1 }
            )
            .frame(height: Self.messageHeight)
            .overlay(alignment: .topLeading) {
                if model.message.isEmpty {
                    Text("Commit message  (C)").foregroundStyle(Color(Theme.mutedText))
                        .padding(.leading, 8).padding(.top, 6)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .background(Color(Theme.field))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay { RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Color(Theme.hairline)) }
            commitButton
        }
        .font(.system(size: 13))
        .padding(.horizontal, Self.edge)
        .padding(.bottom, 12)
    }

    private var commitButton: some View {
        let rule = model.rule
        return Button(action: actions.commit) {
            HStack(spacing: 6) {
                Text(rule.title)
                Text("⌘↩").opacity(0.7).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(DashboardButtonStyle(kind: .accent, fillsWidth: true))
        .disabled(rule.problem != nil || model.busy != nil)
        .help(rule.problem ?? "Commits to \(model.status.branch ?? "")")
        .accessibilityHint(rule.problem ?? "")
    }
}

/// What Git or a Git hook said. All of it can be read and copied.
private struct ProblemBox: View {
    let text: String
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Color(Theme.statusFailed)).accessibilityLabel("Problem")
            ScrollView {
                Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 110)
            .fixedSize(horizontal: false, vertical: true)
            Button(action: onClose) { Image(systemName: "xmark").frame(width: 18, height: 18) }
                .buttonStyle(.plain).foregroundStyle(Color(Theme.mutedText)).accessibilityLabel("Hide this problem")
        }
        .font(.system(size: 12))
        .foregroundStyle(Color(Theme.text))
        .padding(.horizontal, SourceControlView.edge)
        .padding(.vertical, 8)
        .background(Color(Theme.statusFailed).opacity(0.10))
    }
}
