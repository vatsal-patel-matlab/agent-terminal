import Foundation

/// Finds the user's Claude accounts in their own commands and folders.
public enum ClaudeAccountFinder {
    /// `folders` are Claude folders on the disk. Plain `claude` is always first, the others follow by name.
    public static func accounts(in report: ShellReport, folders: [String], home: String) -> [ClaudeAccount] {
        let variables = report.variables.merging(["HOME": home]) { own, _ in own }
        let own = report.definitions.last { $0.name == ClaudeAccount.program }
            .flatMap { folder(in: $0.text, variables: variables) }
        let exported = variables[ClaudeAccount.folderVariable].flatMap { $0.hasPrefix("/") ? $0 : nil }
        let first = ClaudeAccount(
            name: ClaudeAccount.program, folder: own ?? exported ?? ClaudeAccount.standardFolder(home: home),
            command: ClaudeAccount.program
        )
        var found = [first]
        func add(_ account: ClaudeAccount) {
            if !found.contains(where: { $0.id == account.id }) { found.append(account) }
        }
        // Two commands for one folder are one account. The plainest command is the one to use.
        for definition in report.definitions.sorted(by: { ($0.text.count, $0.name) < ($1.text.count, $1.name) }) {
            guard definition.name != ClaudeAccount.program, let folder = folder(in: definition.text, variables: variables)
            else { continue }
            // Without its arguments, a task would start in the wrong place.
            let command = definition.passesArguments ? definition.name : ClaudeAccount.start(in: folder)
            add(ClaudeAccount(name: definition.name, folder: folder, command: command))
        }
        for folder in folders.sorted() {
            let account = ClaudeAccount.inFolder(folder, home: home)
            // Plain `claude` goes somewhere else here, so the variable has to go away first.
            let isHidden = account.command == ClaudeAccount.program
            add(isHidden ? ClaudeAccount(
                name: "claude (standard)", folder: folder,
                command: "env -u \(ClaudeAccount.folderVariable) \(ClaudeAccount.program)"
            ) : account)
        }
        return [first] + found.dropFirst().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The one folder that this command starts Claude with. Nil when it does not start Claude, or when the folder can vary.
    static func folder(in text: String, variables: [String: String]) -> String? {
        let code = text.split(separator: "\n").filter { !$0.drop(while: \.isWhitespace).hasPrefix("#") }.joined(separator: "\n")
        var folders: Set<String> = []
        // `NAME=value` everywhere, and `set -x NAME value` in fish.
        let pattern = #"(?<![A-Za-z0-9_$])\#(ClaudeAccount.folderVariable)=|\bset\s+(-\S+\s+)+\#(ClaudeAccount.folderVariable)\s+"#
        var rest = code[...]
        var others = ""
        while let match = rest.range(of: pattern, options: .regularExpression) {
            guard let value = ShellWord.read(rest[match.upperBound...], variables: variables), value.word.hasPrefix("/")
            else { return nil }
            folders.insert(value.word)
            others += rest[..<match.lowerBound]
            rest = value.rest
        }
        // The folder itself can be called claude too.
        let words = (others + rest).split { $0.isWhitespace || ";&|(){}\"'\\".contains($0) }
        guard folders.count == 1, words.contains(where: { $0 == ClaudeAccount.program || $0.hasSuffix("/\(ClaudeAccount.program)") })
        else { return nil }
        return folders.first
    }
}
