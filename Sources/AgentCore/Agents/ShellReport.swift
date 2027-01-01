import Foundation

/// What the user's own shell knows: its variables, and the commands they made in its start files.
public struct ShellReport: Equatable, Sendable {
    /// A command the user made themselves.
    public struct Definition: Equatable, Sendable {
        public var name: String
        public var text: String
        /// What is typed after the name arrives at Claude.
        public var passesArguments: Bool

        public init(name: String, text: String, isAlias: Bool = false) {
            self.name = name
            self.text = text
            passesArguments = isAlias || ["$@", "${@", "$*", "$argv"].contains(where: text.contains)
        }
    }

    public var variables: [String: String]
    public var definitions: [Definition]

    public init(variables: [String: String] = [:], definitions: [Definition] = []) {
        self.variables = variables
        self.definitions = definitions
    }

    private static let mark = "--agent-terminal-"
    private enum Part: String, CaseIterable { case variables, aliases, functions, end }

    /// What the shell runs to report. It only lists, and changes nothing. Nil for a shell this app cannot ask.
    public static func command(shell: String) -> String? {
        func part(_ part: Part) -> String { "printf '\\n%s\\n' '\(mark)\(part.rawValue)'" }
        let list: (aliases: String, functions: String)
        switch (shell as NSString).lastPathComponent {
        case "zsh", "bash": list = ("builtin alias", "builtin typeset -f")
        // In fish an alias is a function.
        case "fish": list = ("true", "for name in (functions --names); functions $name; end")
        default: return nil
        }
        return [
            part(.variables), "/usr/bin/env", part(.aliases), list.aliases, part(.functions), list.functions, part(.end),
        ].joined(separator: "; ")
    }

    /// Nil when the report is not complete. Anything that the start files print themselves is skipped.
    public static func read(_ output: String) -> ShellReport? {
        var parts: [Part: [Substring]] = [:]
        var current: Part?
        for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix(mark), let next = Part(rawValue: String(line.dropFirst(mark.count))) {
                current = next
                parts[next] = []
            } else if let current {
                parts[current]?.append(line)
            }
        }
        guard parts.count == Part.allCases.count else { return nil }
        return ShellReport(
            variables: variables(parts[.variables] ?? []),
            definitions: (parts[.aliases] ?? []).compactMap(alias) + functions(parts[.functions] ?? [])
        )
    }

    private static func variables(_ lines: [Substring]) -> [String: String] {
        var result: [String: String] = [:]
        for line in lines {
            guard let equals = line.firstIndex(of: "=") else { continue }
            result[String(line[..<equals])] = String(line[line.index(after: equals)...])
        }
        return result
    }

    /// zsh writes `name=value`, and bash writes `alias name=value`.
    private static func alias(_ line: Substring) -> Definition? {
        let text = line.hasPrefix("alias ") ? line.dropFirst("alias ".count) : line
        guard let equals = text.firstIndex(of: "="),
              let value = ShellWord.read(text[text.index(after: equals)...], variables: [:])
        else { return nil }
        return definition(text[..<equals], value.word, isAlias: true)
    }

    /// zsh and bash: `name () {` up to `}`. fish: `function name` up to `end`. The last line starts at the left edge.
    private static func functions(_ lines: [Substring]) -> [Definition] {
        var result: [Definition] = []
        var open: (name: Substring, body: [Substring])?
        for line in lines {
            if let function = open {
                if line == "}" || line == "end" {
                    let text = function.body.joined(separator: "\n")
                    if let found = definition(function.name, text, isAlias: false) { result.append(found) }
                    open = nil
                } else {
                    open?.body.append(line)
                }
            } else if line.hasPrefix("function ") {
                open = (line.dropFirst("function ".count).prefix { $0 != " " }, [])
            } else if let end = line.range(of: " ()") {
                open = (line[..<end.lowerBound], [])
            }
        }
        return result
    }

    /// The name is typed in a shell later, so it must be a plain one.
    private static func definition(_ name: Substring, _ text: String, isAlias: Bool) -> Definition? {
        let isPlain = name.first.map { $0 != "-" } == true
            && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
        return isPlain ? Definition(name: String(name), text: text, isAlias: isAlias) : nil
    }
}
