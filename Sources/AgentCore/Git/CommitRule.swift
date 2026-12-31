import Foundation

/// What the Commit button does now, in its own words.
public struct CommitRule: Equatable, Sendable {
    public var title: String
    /// Nothing is staged, so everything on the list goes in.
    public var includesAll: Bool
    /// Why it cannot be pressed.
    public var problem: String?

    public init(title: String, includesAll: Bool, problem: String?) {
        self.title = title
        self.includesAll = includesAll
        self.problem = problem
    }

    public static func find(_ changes: ChangeList, message: String, branch: String?) -> CommitRule {
        let includesAll = changes.staged.isEmpty
        let count = includesAll ? changes.unstaged.count : changes.staged.count
        let files = count == 1 ? "1 file" : "\(count) files"
        let title = count == 0 ? "Commit" : includesAll && count > 1 ? "Commit all \(files)" : "Commit \(files)"
        var rule = CommitRule(title: title, includesAll: includesAll, problem: nil)
        if !changes.conflicts.isEmpty {
            rule.problem = "Solve the conflicts first"
        } else if count == 0 {
            rule.problem = "Nothing to commit"
        } else if branch == nil {
            rule.problem = "No branch is open, so the commit could get lost"
        } else if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rule.problem = "Write a message first"
        }
        return rule
    }
}
