import Foundation

/// Turns a task into a worktree name that never needs quoting in a shell.
public enum WorktreeName {
    public static let maxLength = 40
    public static let fallback = "task"

    public static func fromTask(_ task: String) -> String {
        let folded = task.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: posix)
        var scalars: [Character] = []
        var lastWasDash = false
        for character in folded.lowercased() {
            if isNameCharacter(character) {
                scalars.append(character)
                lastWasDash = false
            } else if !lastWasDash, !scalars.isEmpty {
                scalars.append("-")
                lastWasDash = true
            }
        }
        while scalars.last == "-" { scalars.removeLast() }
        while let first = scalars.first, !isLetter(first) {
            scalars.removeFirst()
        }
        if scalars.isEmpty { return fallback }
        if scalars.count > maxLength {
            scalars = Array(scalars.prefix(maxLength))
            while scalars.last == "-" { scalars.removeLast() }
        }
        if scalars.isEmpty || !isLetter(scalars[0]) { return fallback }
        return String(scalars)
    }

    public static func isAllowed(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= maxLength, let first = name.first, isLetter(first) else {
            return false
        }
        return name.allSatisfy(isNameCharacter)
    }

    public static func refusal(name: String, existingFolders: Set<String>, existingBranches: Set<String>) -> String? {
        if !isAllowed(name) {
            return "Use a name that starts with a letter and has only a-z, 0-9 and -."
        }
        if existingFolders.contains(folderName(for: name)) {
            return "The folder \(GitLimits.worktreeFolder)/\(name) already exists."
        }
        if existingBranches.contains(branchName(for: name)) {
            return "The branch \(branchName(for: name)) already exists."
        }
        return nil
    }

    public static func branchName(for name: String) -> String {
        GitLimits.worktreeBranchPrefix + name
    }

    public static func folderName(for name: String) -> String {
        name
    }

    private static let posix = Locale(identifier: "en_US_POSIX")

    private static func isNameCharacter(_ character: Character) -> Bool {
        isLetter(character) || character.isNumber && character.isASCII || character == "-"
    }

    private static func isLetter(_ character: Character) -> Bool {
        character.isASCII && character.isLetter && character.isLowercase
    }
}
