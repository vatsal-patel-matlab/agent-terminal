import Foundation

/// Refuses Git arguments that can lose work. Looking and merging never use these.
public enum GitSafety {
    public static func isForbidden(_ arguments: [String]) -> Bool {
        guard let command = arguments.first else { return true }
        if command == "push" { return !isPlainPush(arguments) }
        if forbiddenCommands.contains(command) { return true }
        if arguments.contains("--force") || arguments.contains("-f") { return true }
        if arguments.contains("--force-with-lease") { return true }
        if command == "reset", arguments.contains("--hard") { return true }
        if command == "branch", arguments.contains("-D") { return true }
        if command == "worktree", arguments.contains("remove"), arguments.contains("--force") {
            return true
        }
        return false
    }

    /// One branch to the branch with the same name, and nothing else. No force, no delete, no other target.
    public static func pushArguments(branch: String, remote: String) -> [String] {
        ["push", "-u", remote, "refs/heads/\(branch):refs/heads/\(branch)"]
    }

    private static func isPlainPush(_ arguments: [String]) -> Bool {
        guard arguments.count == 4, !arguments[2].hasPrefix("-") else { return false }
        let sides = arguments[3].components(separatedBy: ":")
        let prefix = "refs/heads/"
        guard sides.count == 2, sides[0] == sides[1], sides[0].hasPrefix(prefix), sides[0].count > prefix.count else { return false }
        return arguments == pushArguments(branch: String(sides[0].dropFirst(prefix.count)), remote: arguments[2])
    }

    private static let forbiddenCommands: Set<String> = [
        "clean", "stash", "checkout",
    ]
}
