import Foundation

public struct RemovalCheck: Equatable, Sendable {
    public var allowed: Bool
    public var reason: String?
    public var ignoredFiles: [String]
    public var keepsBranch: Bool

    public init(allowed: Bool, reason: String?, ignoredFiles: [String], keepsBranch: Bool) {
        self.allowed = allowed
        self.reason = reason
        self.ignoredFiles = ignoredFiles
        self.keepsBranch = keepsBranch
    }
}

public enum RemovalRule {
    public static func check(
        inUse: Bool, dirty: Bool?, locked: Bool, ignoredFiles: [String]?, unmergedCommits: Bool
    ) -> RemovalCheck {
        // Nil means that Git did not answer. That is never read as "nothing to lose".
        guard let dirty, let ignoredFiles else {
            return blocked("Git did not answer.", ignoredFiles ?? [], unmergedCommits)
        }
        if inUse {
            return blocked("A tab is using this worktree. Close its tab to remove it.", ignoredFiles, unmergedCommits)
        }
        if dirty {
            return blocked("This worktree has uncommitted work.", ignoredFiles, unmergedCommits)
        }
        if locked {
            return blocked("This worktree is locked.", ignoredFiles, unmergedCommits)
        }
        var reasons: [String] = []
        if unmergedCommits {
            reasons.append("The folder will be removed. The branch stays because it has unmerged commits.")
        }
        if !ignoredFiles.isEmpty {
            reasons.append(ignoredWarning(ignoredFiles))
        }
        return RemovalCheck(
            allowed: true, reason: reasons.isEmpty ? nil : reasons.joined(separator: "\n\n"), ignoredFiles: ignoredFiles, keepsBranch: unmergedCommits
        )
    }

    public static func ignoredWarning(_ files: [String]) -> String {
        var list = files.prefix(maxListedFiles).joined(separator: ", ")
        if files.count > maxListedFiles { list += " and \(files.count - maxListedFiles) more" }
        return "These files are not in Git and will be deleted: \(list)"
    }

    private static let maxListedFiles = 20

    private static func blocked(_ reason: String, _ ignored: [String], _ unmerged: Bool) -> RemovalCheck {
        RemovalCheck(allowed: false, reason: reason, ignoredFiles: ignored, keepsBranch: unmerged)
    }
}
