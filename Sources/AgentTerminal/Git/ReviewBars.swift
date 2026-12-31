import AgentCore
import SwiftUI

/// What the bars above and below the diff show.
@MainActor
final class ReviewBarModel: ObservableObject {
    @Published var title = ""
    @Published var scope = ReviewScope.notCommitted
    @Published var load = DiffLoad()
    @Published var commentCount = 0
    @Published var sendTitle = "Send to Claude"
    @Published var sendEnabled = false
    @Published var sendHint: String?

    var hasLines: Bool { !load.files.isEmpty && !load.tooLarge }
    /// Only with comments, or with room for the hint.
    func showsFooter(isNarrow: Bool) -> Bool { commentCount > 0 || (hasLines && !isNarrow) }
}

/// Says what the lines below are, in one row.
struct ReviewHeaderBar: View {
    static let height: CGFloat = 34

    @ObservedObject var model: ReviewBarModel
    let isNarrow: Bool
    let onScope: (ReviewScope) -> Void

    var body: some View {
        HStack(spacing: 8) {
            scopes
            Spacer(minLength: 4)
            if model.load.files.count > 1 {
                Text("\(model.load.files.count) files").foregroundStyle(Color(Theme.mutedText)).fixedSize()
            }
            lineCounts
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(Theme.raised))
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// The file or commit that was chosen above, and the way back to everything.
    private var scopes: some View {
        Menu {
            choice("Everything not committed", .notCommitted)
            choice(wholeBranch, .allChanges)
        } label: {
            HStack(spacing: 5) {
                Text(title).lineLimit(1).truncationMode(.middle).foregroundStyle(Color(Theme.text))
                if let place { Text(place).foregroundStyle(Color(Theme.mutedText)).fixedSize() }
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color(Theme.mutedText))
            }
            .font(.system(size: 12, weight: .medium))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help(model.scope.file ?? "Choose what the lines below show")
        .accessibilityLabel("Shows \(title) \(place ?? "")")
    }

    private func choice(_ text: String, _ scope: ReviewScope) -> some View {
        Button { onScope(scope) } label: {
            if scope == model.scope { Label(text, systemImage: "checkmark") } else { Text(text) }
        }
    }

    private var wholeBranch: String { "Whole branch, \(model.title)" }

    private var title: String {
        switch model.scope {
        case .allChanges: return wholeBranch
        case .notCommitted: return "Everything not committed"
        case .staged(let path), .unstaged(let path), .conflict(let path):
            return VisibleText.show((path as NSString).lastPathComponent)
        case .commit(let id): return "Commit \(id.prefix(GitLimits.shortCommitLength))"
        }
    }

    private var place: String? {
        switch model.scope {
        case .staged: return "staged"
        case .unstaged: return "not staged"
        case .conflict: return "conflict"
        case .allChanges, .notCommitted, .commit: return nil
        }
    }

    @ViewBuilder private var lineCounts: some View {
        if model.hasLines {
            let added = model.load.files.reduce(0) { $0 + $1.added }
            let removed = model.load.files.reduce(0) { $0 + $1.removed }
            HStack(spacing: 6) {
                if added > 0 { Text(verbatim: "+\(added)").foregroundStyle(Color(Theme.statusDone)) }
                if removed > 0 { Text(verbatim: "−\(removed)").foregroundStyle(Color(Theme.statusFailed)) }
            }
            .font(.system(size: 11).monospacedDigit())
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(added) lines added, \(removed) lines removed")
        }
    }
}

struct ReviewFooterBar: View {
    static let height: CGFloat = 40
    static let hintHeight: CGFloat = 22

    @ObservedObject var model: ReviewBarModel
    let isNarrow: Bool
    let onClear: () -> Void
    let onSend: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            Group {
                if model.commentCount == 0 { hint } else { comments }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(.system(size: 12))
        .foregroundStyle(Color(Theme.mutedText))
    }

    private var hint: some View {
        HStack(spacing: 14) {
            Text("↩ comment for Claude")
            if model.scope.hunkAction != nil { Text(model.scope.hunkAction == "Stage block" ? "S stage block" : "S unstage block") }
            if model.scope.file == nil {
                Text("[ ] other file")
                Text("← → fold")
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11)).lineLimit(1)
    }

    private var comments: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Label(model.commentCount == 1 ? "1 comment" : "\(model.commentCount) comments", systemImage: "text.bubble.fill")
                    .foregroundStyle(Color(Theme.text)).fixedSize()
                Spacer(minLength: 4)
                Button("Clear", action: onClear)
                    .buttonStyle(DashboardButtonStyle(kind: .quiet))
                    .accessibilityLabel("Clear comments")
                Button(model.sendTitle, action: onSend)
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .disabled(!model.sendEnabled)
            }
            if let sendHint = model.sendHint {
                Label(sendHint, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color(Theme.statusPermission)).lineLimit(1).help(sendHint)
            }
        }
    }
}
