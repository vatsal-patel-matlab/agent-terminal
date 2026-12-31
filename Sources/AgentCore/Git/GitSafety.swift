import Foundation

/// Refuses Git arguments that can lose work. Looking and merging never use these.
public enum GitSafety {
    public static func isForbidden(_ arguments: [String]) -> Bool {
        guard let command = arguments.first else { return true }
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

    private static let forbiddenCommands: Set<String> = [
        "push", "clean", "stash", "checkout",
    ]
}
