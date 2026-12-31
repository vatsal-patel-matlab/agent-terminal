import Foundation

/// Branches on the remote, as the last fetch saw them.
public struct RemoteBranches: Equatable, Sendable {
    public var remote: String
    /// Name without the remote, and its commit.
    public var commits: [String: String]
    public var defaultBranch: String?

    public init(remote: String, commits: [String: String], defaultBranch: String? = nil) {
        self.remote = remote
        self.commits = commits
        self.defaultBranch = defaultBranch
    }

    /// Asks Git for the name, the commit and, for `origin/HEAD`, the branch it points to.
    public static let format = "%(refname:lstrip=2)%00%(objectname)%00%(symref:lstrip=2)"

    /// Nil when there is no remote branch, so nothing can go through a pull request.
    public static func parse(_ lines: [String]) -> RemoteBranches? {
        let refs = lines.map { $0.components(separatedBy: "\0") }.filter { $0.count == 3 && $0[0].contains("/") }
        let remotes = refs.compactMap { $0[0].split(separator: "/").first.map(String.init) }
        guard let remote = remotes.contains("origin") ? "origin" : remotes.first else { return nil }
        let prefix = remote + "/"
        var result = RemoteBranches(remote: remote, commits: [:])
        for ref in refs where ref[0].hasPrefix(prefix) {
            let name = String(ref[0].dropFirst(prefix.count))
            if name == "HEAD" {
                result.defaultBranch = ref[2].hasPrefix(prefix) ? String(ref[2].dropFirst(prefix.count)) : nil
            } else {
                result.commits[name] = ref[1]
            }
        }
        return result.commits.isEmpty ? nil : result
    }

    // ponytail: a fixed list. Make it a setting per project when step 6 brings settings.
    private static let sharedNames: Set<String> = [
        "main", "master", "trunk", "develop", "development", "dev", "staging", "stage", "production", "prod",
        "preprod", "uat", "qa", "test", "release",
    ]

    /// A branch of the team or of an environment. Work reaches it only through a pull request.
    public func isShared(_ branch: String) -> Bool {
        let name = branch.lowercased()
        return branch == defaultBranch || Self.sharedNames.contains(name) || name.hasPrefix("release/")
    }

    /// Where a pull request can go, the usual ones first.
    public var targets: [String] {
        let names = commits.keys.sorted()
        return names.filter(isShared) + names.filter { !isShared($0) }
    }

    /// Without a choice of the user: the branch that new work usually goes to.
    public var usualTarget: String? {
        let first = ["develop", "development", "dev", defaultBranch, "main", "master"].compactMap { $0 }
        return first.first { commits[$0] != nil }
    }
}

/// Where the work of one folder goes: which branch gets the commits, and what happens to that branch.
public struct BranchWay: Equatable, Sendable {
    public enum Goal: Equatable, Sendable {
        /// Into the branch that is open in the project folder, on this Mac only.
        case merge(into: String)
        case pullRequest(into: String)

        public var branch: String {
            switch self {
            case .merge(let branch), .pullRequest(let branch): return branch
            }
        }
    }

    public var branch: String?
    /// The open branch belongs to the team, so new work needs a branch of its own first.
    public var isShared: Bool
    public var goal: Goal?

    public init(branch: String?, isShared: Bool = false, goal: Goal? = nil) {
        self.branch = branch
        self.isShared = isShared
        self.goal = goal
    }

    /// `mainBranch` is the branch in the project folder, `chosen` the target that the user picked last.
    public static func find(
        branch: String?, isMain: Bool, mainBranch: String?, remote: RemoteBranches?, chosen: String?
    ) -> BranchWay {
        guard let remote else {
            return BranchWay(branch: branch, goal: isMain ? nil : mainBranch.map { .merge(into: $0) })
        }
        if let branch, remote.isShared(branch) {
            return BranchWay(branch: branch, isShared: true, goal: .pullRequest(into: branch))
        }
        // Never the user's own branch in the project folder: it changes with every other task.
        let known = [chosen, mainBranch.flatMap { remote.isShared($0) ? $0 : nil }, remote.usualTarget].compactMap { $0 }
        let target = known.first { remote.commits[$0] != nil && $0 != branch }
        return BranchWay(branch: branch, goal: target.map { .pullRequest(into: $0) })
    }
}
