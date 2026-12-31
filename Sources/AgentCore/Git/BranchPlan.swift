import Foundation

/// A step that needs a choice first. The sheet shows these words, so nobody has to guess what goes where.
public enum BranchPlan: Equatable, Sendable {
    /// Commits on a new branch, because `from` belongs to the team.
    case newBranch(from: String, files: Int)
    case pullRequest(branch: String, commits: Int)
    /// Moves an agent out of the project folder.
    case separateCopy(branch: String, main: String)

    public var title: String {
        switch self {
        case .newBranch: return "Commit to a new branch"
        case .pullRequest: return "Open a pull request"
        case .separateCopy: return "Move to a separate copy"
        }
    }

    public var button: String {
        switch self {
        case .newBranch: return "Ask Claude to commit"
        case .pullRequest: return "Ask Claude to open it"
        case .separateCopy: return "Move"
        }
    }

    /// Where the work is now.
    public var source: String {
        switch self {
        case .newBranch(let from, _): return from
        case .pullRequest(let branch, _): return branch
        case .separateCopy: return "Project folder"
        }
    }

    /// Over the name or the target that the user chooses.
    public var destinationLabel: String {
        switch self {
        case .newBranch: return "To the new branch"
        case .pullRequest: return "Into"
        case .separateCopy: return "Name of the copy"
        }
    }

    /// What happens after the button, in order. `value` is the name or the target that the user chose.
    public func steps(_ value: String) -> [String] {
        switch self {
        case .newBranch(let from, let files):
            return ["Make the branch \(value) from \(from)", "Commit \(Self.files(files)) there"]
        case .pullRequest(let branch, let commits):
            return [
                "Push \(branch) with \(commits == 1 ? "1 commit" : "\(commits) commits")",
                "Open a pull request from \(branch) into \(value)",
            ]
        case .separateCopy(let branch, _):
            return [
                "Make a copy of the project in \(GitLimits.worktreeFolder)/\(value)",
                "Give it its own branch, \(WorktreeName.branchName(for: value)), from \(branch)",
                "Ask Claude to move the files that it changed itself, and to go on there",
            ]
        }
    }

    /// What does not happen. This is what people worry about.
    public func note(_ value: String) -> String {
        switch self {
        case .newBranch(let from, _):
            return "\(from) is a shared branch, so it stays as it is. Nothing is pushed."
        case .pullRequest:
            return "Nothing is merged now. \(value) changes only when the pull request is approved and merged."
        case .separateCopy:
            return "Files of other agents and your own edits stay where they are. So do files that Git ignores, such as .env. Nothing is committed."
        }
    }

    /// What Claude is asked. Nil for a value that is no safe branch name.
    public func prompt(_ value: String) -> String? {
        guard Self.isBranchName(value) else { return nil }
        switch self {
        case .separateCopy(_, let main):
            let path = "\(main)/\(GitLimits.worktreeFolder)/\(value)"
            return "Move your work to a separate copy of this project. It is ready at \(path), on the same commit as here. "
                + "1. Copy the files that you changed or made for this task to the same place there. "
                + "2. Check the copies, then undo those same changes here. Leave everything that you did not change yourself. "
                + "If a file here also has changes of somebody else, do not undo it, and tell me. "
                + "3. Use your EnterWorktree tool with the path \(path) and go on there."
        case .newBranch(let from, _):
            return "Create the branch \(value) from here, switch to it, and commit your work there. "
                + "Do not commit to \(from), and do not push."
        case .pullRequest(let branch, _):
            return "Push the branch \(branch) and open a pull request from it into \(value). "
                + "If this branch already has an open pull request, only update it. "
                + "Do not merge it, and do not push to \(value). Then give me the link."
        }
    }

    /// The part of Git's rules that people meet, and nothing that a shell could read as a command.
    public static func isBranchName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, let last = name.unicodeScalars.last, name.count <= 100 else { return false }
        let letters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        guard letters.contains(first), letters.union(["_", "-"]).contains(last), !name.hasSuffix(".lock") else { return false }
        return name.unicodeScalars.allSatisfy(letters.union(["-", "_", ".", "/", "#", "+"]).contains)
            && !name.contains("..") && !name.contains("//") && !name.contains("/.")
    }

    private static func files(_ count: Int) -> String {
        count == 1 ? "1 changed file" : "\(count) changed files"
    }
}
