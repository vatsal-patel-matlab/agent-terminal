import Foundation

/// What brings this branch and its remote together.
public enum SyncStep: Equatable, Sendable {
    /// The remote does not have this branch yet.
    case publish(remote: String)
    case push(Int, remote: String)
    case pull(Int, remote: String)
    /// Both sides have commits of their own.
    case diverged(ahead: Int, behind: Int, remote: String)
    case upToDate(remote: String)

    /// Nil without a remote or a branch. A branch that only *started* from `origin/main` follows it in Git's
    /// eyes, but its commits must never go there, so another name counts as not published.
    public static func find(status: GitStatus, remotes: [String]) -> SyncStep? {
        guard status.kind == .ready, let branch = status.branch, !remotes.isEmpty else { return nil }
        let remote = remotes.contains("origin") ? "origin" : remotes[0]
        guard let own = remotes.first(where: { status.upstream == "\($0)/\(branch)" }),
              let ahead = status.ahead, let behind = status.behind
        else { return .publish(remote: remote) }
        switch (ahead > 0, behind > 0) {
        case (true, true): return .diverged(ahead: ahead, behind: behind, remote: own)
        case (true, false): return .push(ahead, remote: own)
        case (false, true): return .pull(behind, remote: own)
        case (false, false): return .upToDate(remote: own)
        }
    }

    public var remote: String {
        switch self {
        case .publish(let remote), .push(_, let remote), .pull(_, let remote), .diverged(_, _, let remote), .upToDate(let remote):
            return remote
        }
    }

    public var title: String {
        switch self {
        case .publish: return "Publish branch"
        case .push(let count, _): return "Push \(count)"
        case .pull(let count, _): return "Pull \(count)"
        case .diverged(let ahead, let behind, _): return "\(ahead) to push, \(behind) to pull"
        case .upToDate: return "Fetch"
        }
    }

    public func hint(branch: String) -> String {
        switch self {
        case .publish(let remote): return "Pushes \(branch) to \(remote) for the first time"
        case .push(let count, let remote): return "Pushes \(Self.commits(count)) to \(remote)/\(branch)"
        case .pull(let count, let remote): return "Brings \(Self.commits(count)) from \(remote)/\(branch) into this folder"
        case .diverged(_, _, let remote): return "Asks Claude to merge \(remote)/\(branch) in first"
        case .upToDate(let remote): return "Up to date. Asks \(remote) for new commits."
        }
    }

    private static func commits(_ count: Int) -> String { count == 1 ? "1 commit" : "\(count) commits" }
}
