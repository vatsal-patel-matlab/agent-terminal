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
        VStack(spacing: 6) {
            mark.accessibilityHidden(true)
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(Theme.text))
            if let explanation {
                Text(explanation)
                    .font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText))
                    .multilineTextAlignment(.center).lineSpacing(2)
            }
            button.buttonStyle(DashboardButtonStyle(kind: .filled)).padding(.top, 10)
        }
        .frame(maxWidth: 300)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var mark: some View {
        switch state {
        case .loading: ProgressView().controlSize(.small)
        case .failed: symbol("exclamationmark.triangle", color: Theme.statusFailed)
        case .noChanges, .allCommitted, .nothingHere: EmptyView()
        }
    }

    private func symbol(_ name: String, color: NSColor) -> some View {
        Image(systemName: name).font(.system(size: 18)).foregroundStyle(Color(color))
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
        case .noChanges, .allCommitted, .nothingHere: return nil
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
