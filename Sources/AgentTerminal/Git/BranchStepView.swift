import AgentCore
import SwiftUI

/// The way of the work in words, with the real branch names. A tick is on what is done.
struct BranchTrack: View {
    let stations: [BranchStep.Station]

    var body: some View {
        HStack(spacing: 7) {
            ForEach(Array(stations.enumerated()), id: \.offset) { index, item in
                if index > 0 { Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color(Theme.mutedText)) }
                HStack(spacing: 4) {
                    if item.isDone {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .semibold))
                    }
                    Text(item.title).lineLimit(1).truncationMode(.middle).help(item.title)
                }
                .foregroundStyle(Color(item.isDone ? Theme.text : Theme.mutedText))
            }
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stations.map { "\($0.title), \($0.isDone ? "done" : "not yet")" }.joined(separator: ". "))
    }
}

/// The button for the next step. Only the last step of a branch is in the accent colour.
struct NextStepButton: View {
    let action: BranchAction
    let press: () -> Void
    var shortcut: String?
    var isSmall = false

    var body: some View {
        Button(action.title, action: press)
            .buttonStyle(DashboardButtonStyle(kind: action == .merge || action == .pullRequest ? .accent : .filled, isSmall: isSmall))
            .help(shortcut.map { "\(hint) (\($0))" } ?? hint)
    }

    private var hint: String {
        switch action {
        case .commit, .mergeIn: return "Sends to Claude: \(action.prompt ?? "")"
        case .commitToNewBranch: return "Shows where the commit goes first. The open branch is shared, so it stays as it is."
        case .pullRequest: return "Shows what is pushed and where it goes. Nothing is merged."
        case .merge: return "Shows the checks first. Nothing is merged yet."
        case .startClaude: return "Opens Claude in this worktree, in the background"
        case .remove: return "Deletes this folder. Asks first."
        }
    }
}
