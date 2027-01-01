import SwiftUI

/// What the diff area says when there are no lines to show.
struct DiffEmptyView: View {
    enum State: Equatable {
        case loading
        case failed
        case noChanges
        case allCommitted
        /// The chosen file has no lines to show, such as an empty one.
        case nothingHere

        /// Nil when there are files to show.
        init?(_ load: DiffLoad, scope: ReviewScope) {
            if load.failed {
                self = .failed
            } else if !load.files.isEmpty {
                return nil
            } else if load.stamp == nil {
                self = .loading
            } else {
                switch scope {
                case .allChanges: self = .noChanges
                case .notCommitted: self = .allCommitted
                case .staged, .unstaged, .conflict, .commit: self = .nothingHere
                }
            }
        }
    }

    let state: State
    let onReload: () -> Void
    let onShowAll: () -> Void

    var body: some View {
        if state == .loading {
            ProgressView(title).controlSize(.small).font(.system(size: 12))
                .foregroundStyle(Color(Theme.mutedText))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            EmptyPage(symbol: symbol, title: title, text: explanation, tint: tint) {
                button.buttonStyle(DashboardButtonStyle(kind: .filled))
            }
        }
    }

    private var symbol: String {
        switch state {
        case .loading: return "hourglass"
        case .failed: return "exclamationmark.triangle"
        case .noChanges, .nothingHere: return "doc.text"
        case .allCommitted: return "checkmark"
        }
    }

    private var tint: NSColor {
        switch state {
        case .failed: return Theme.statusFailed
        case .allCommitted: return Theme.statusDone
        case .loading, .noChanges, .nothingHere: return Theme.mutedText
        }
    }

    @ViewBuilder private var button: some View {
        switch state {
        case .failed: Button("Try again", action: onReload)
        case .allCommitted: Button("Show whole branch", action: onShowAll)
        case .loading, .noChanges, .nothingHere: EmptyView()
        }
    }

    private var title: String {
        switch state {
        case .loading: return "Loading changes…"
        case .failed: return "Git did not answer"
        case .noChanges: return "No changes yet"
        case .allCommitted: return "Everything is committed"
        case .nothingHere: return "No lines to show"
        }
    }

    private var explanation: String? {
        switch state {
        case .loading: return nil
        case .failed: return "The changes could not be read, so there may be some that you do not see here."
        case .noChanges: return "What an agent changes in this folder is shown here line by line."
        case .allCommitted, .nothingHere: return nil
        }
    }
}

/// Lines never jump by themselves, so a change asks first.
struct DiffChangedBanner: View {
    let onReload: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath").accessibilityHidden(true)
            Text("The files have changed").lineLimit(1)
            Spacer(minLength: 8)
            Button("Reload", action: onReload)
                .buttonStyle(DashboardButtonStyle(kind: .filled))
                .accessibilityLabel("Files changed. Reload")
        }
        .font(.system(size: 12))
        .foregroundStyle(Color(Theme.statusPermission))
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(Theme.statusPermission).opacity(0.1))
    }
}
