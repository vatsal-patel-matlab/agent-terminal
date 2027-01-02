import AgentCore
import SwiftUI

/// The problem in plain words. `MergeCheck.title` says what should be true, which reads wrong on a problem.
struct MergeCardText {
    var headline: String
    var explanation: String
    var offer: MergeOffer?

    init(headline: String, explanation: String) {
        self.headline = headline
        self.explanation = explanation
    }

    init(_ check: MergeCheck) {
        offer = check.offer
        switch check.offer {
        case .askToCommit:
            headline = "Some work is not committed yet"
            explanation = "\(check.detail) Only committed work is merged. Claude can commit it for you."
        case .askToMergeIn(let branch) where check.verdict == .block:
            headline = "This branch and \(branch) changed the same lines"
            explanation = "\(check.detail)\nClaude can bring \(branch) into this branch and solve it there."
        case .askToMergeIn(let branch):
            headline = "\(branch) has newer commits"
            explanation = "Tests in this worktree do not cover them. Claude can bring them in first."
        case .openMainFolder:
            headline = "The main folder is not ready"
            explanation = "\(check.detail) Open it in a tab to sort that out, then merge again."
        case nil:
            headline = check.detail
            explanation = "Needed before you can merge: \(check.title.prefix(1).lowercased() + check.title.dropFirst())."
        }
    }
}

struct MergeCheckCard: View {
    let text: MergeCardText
    let isBlock: Bool
    let onOffer: (MergeOffer) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isBlock ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 14)).foregroundStyle(Color(color))
                .frame(width: 18, height: 18)
                .accessibilityLabel(isBlock ? "Blocked" : "Note")
            VStack(alignment: .leading, spacing: 4) {
                Text(text.headline)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(Theme.text))
                Text(text.explanation)
                    .font(.system(size: 12)).lineSpacing(2).foregroundStyle(Color(Theme.codeText))
                    .textSelection(.enabled)
                if let offer = text.offer {
                    Button(offer.title) { onOffer(offer) }
                        .buttonStyle(DashboardButtonStyle(kind: .filled)).padding(.top, 6)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color(color).opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius))
        .overlay { RoundedRectangle(cornerRadius: Theme.paneRadius).stroke(Color(color).opacity(0.3), lineWidth: 1) }
        .accessibilityElement(children: .contain)
    }

    private var color: NSColor { isBlock ? Theme.statusFailed : Theme.statusPermission }
}

/// Nobody needs to read what is fine, so it is one line that opens.
struct MergePassedChecks: View {
    let checks: [MergeCheck]
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { isOpen.toggle() } label: {
                HStack(spacing: 10) {
                    mark
                    Text(checks.count == 1 ? "1 check passed" : "\(checks.count) checks passed")
                        .font(.system(size: 13)).foregroundStyle(Color(Theme.text))
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(Theme.mutedText))
                    Spacer()
                }
                .frame(height: 28)
                // The fill reaches past the words, and the mark stays in line with the cards.
                .padding(.horizontal, 6)
                .hoverFace()
                .padding(.horizontal, -6)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "open" : "closed")
            if isOpen {
                ForEach(Array(checks.enumerated()), id: \.offset) { _, check in row(check) }
            }
        }
    }

    private var mark: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 14)).foregroundStyle(Color(Theme.statusDone)).frame(width: 18)
            .accessibilityHidden(true)
    }

    private func row(_ check: MergeCheck) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(check.title).foregroundStyle(Color(Theme.codeText))
            Spacer(minLength: 12)
            Text(check.detail).foregroundStyle(Color(Theme.mutedText)).multilineTextAlignment(.trailing)
        }
        .font(.system(size: 12))
        .padding(.leading, 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Passed, \(check.title), \(check.detail)")
    }
}
