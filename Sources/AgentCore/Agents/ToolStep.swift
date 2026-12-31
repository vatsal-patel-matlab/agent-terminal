import Foundation

/// One tool, as a kind and a short line. Never keeps file contents or command output.
public enum ToolStep {
    public static let textLimit = 200

    public enum Kind: String, Equatable, Sendable {
        case read, search, edit, run, agent, web, other, wait, fail
    }

    public struct Line: Equatable, Sendable {
        public var kind: Kind
        public var text: String
        public var command: String?
        public var path: String?

        public init(kind: Kind, text: String, command: String? = nil, path: String? = nil) {
            self.kind = kind
            self.text = text
            self.command = command
            self.path = path
        }
    }

    public static func line(from event: HookEvent, worktree: String?, finished: Bool, failed: Bool) -> Line {
        let name = event.tool.name ?? toolName(event) ?? ""
        let path = shownPath(event.tool.shownPath, worktree: worktree)
        if failed {
            return failedLine(name: name, event: event, path: path)
        }
        switch name {
        case "Read":
            return Line(kind: .read, text: readText(path: path, finished: finished), path: path)
        case "Grep", "Glob":
            return Line(kind: .search, text: searchText(event: event, finished: finished), path: path)
        case "Edit", "Write", "NotebookEdit":
            let file = path ?? "a file"
            let verb = finished ? "Edited" : "Editing"
            return Line(kind: .edit, text: cut("\(verb) \(file)"), path: path)
        case "Bash", "PowerShell":
            return bashLine(event, finished: finished)
        case "Agent":
            return Line(kind: .agent, text: "Asked a helper agent")
        case "WebFetch":
            let host = host(of: event.tool.url) ?? "a page"
            return Line(kind: .web, text: cut("Looked at \(host)"))
        case "WebSearch":
            return Line(kind: .web, text: "Searched the web")
        case "AskUserQuestion":
            return Line(kind: .wait, text: "Waiting for you")
        case "":
            return Line(kind: .other, text: "Used a tool")
        default:
            return Line(kind: .other, text: cut("Used \(VisibleText.show(name))"))
        }
    }

    public static func shownPath(_ path: String?, worktree: String?) -> String? {
        guard var path, !path.isEmpty else { return nil }
        if let worktree, !worktree.isEmpty {
            let prefix = worktree.hasSuffix("/") ? worktree : worktree + "/"
            if path.hasPrefix(prefix) {
                path = String(path.dropFirst(prefix.count))
            } else if path == worktree {
                path = (worktree as NSString).lastPathComponent
            }
        }
        return cut(VisibleText.show(path))
    }

    public static func firstErrorLine(_ error: String?) -> String? {
        guard let error, !error.isEmpty else { return nil }
        let lines = error.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let useful = lines.first { line in
            !line.isEmpty && !line.lowercased().hasPrefix("exit code")
        } ?? lines.first { !$0.isEmpty }
        return useful.map { cut(VisibleText.show(String($0))) }
    }

    /// Numbers and times do not count, so two runs of the same failure match.
    public static func errorKey(_ error: String?) -> String {
        let line = firstErrorLine(error) ?? ""
        let stripped = line.replacingOccurrences(of: "[0-9]+(\\.[0-9]+)?", with: "#", options: .regularExpression)
        return stripped.lowercased()
    }

    public static func durationText(_ ms: Int?) -> String? {
        guard let ms, ms >= 0 else { return nil }
        if ms < 1000 { return "\(ms)ms" }
        let seconds = ms / 1000
        if seconds < 60 { return "\(seconds)s" }
        return "\(seconds / 60)m"
    }

    static func cut(_ text: String) -> String {
        let shown = VisibleText.show(text)
        return shown.count <= textLimit ? shown : String(shown.prefix(textLimit))
    }

    private static func failedLine(name: String, event: HookEvent, path: String?) -> Line {
        if name == "Bash" || name == "PowerShell" {
            let command = cut(VisibleText.show(event.tool.command ?? "a command"))
            var text = "\(command) failed"
            if let error = firstErrorLine(event.tool.error) { text += ": \(error)" }
            return Line(kind: .fail, text: cut(text), command: command)
        }
        if let path {
            var text = "Could not use \(path)"
            if let error = firstErrorLine(event.tool.error) { text += ": \(error)" }
            return Line(kind: .fail, text: cut(text), path: path)
        }
        let label = name.isEmpty ? "a tool" : VisibleText.show(name)
        var text = "\(label) failed"
        if let error = firstErrorLine(event.tool.error) { text += ": \(error)" }
        return Line(kind: .fail, text: cut(text))
    }

    private static func bashLine(_ event: HookEvent, finished: Bool) -> Line {
        let command = cut(VisibleText.show(event.tool.command ?? "a command"))
        let verb = finished ? "Ran" : "Running"
        return Line(kind: .run, text: cut("\(verb) \(command)"), command: command)
    }

    private static func readText(path: String?, finished: Bool) -> String {
        let verb = finished ? "Read" : "Reading"
        if let path { return cut("\(verb) \(path)") }
        return "\(verb) a file"
    }

    private static func searchText(event: HookEvent, finished: Bool) -> String {
        let verb = finished ? "Searched" : "Searching"
        if let pattern = event.tool.pattern, !pattern.isEmpty {
            return cut("\(verb) \(VisibleText.show(pattern))")
        }
        return verb
    }

    private static func toolName(_ event: HookEvent) -> String? {
        switch event.kind {
        case .preToolUse(let name), .permissionRequest(let name, _):
            return name
        default:
            return event.tool.name
        }
    }

    private static func host(of url: String?) -> String? {
        guard let url, let parsed = URL(string: url), let host = parsed.host, !host.isEmpty else {
            return url.map { cut(VisibleText.show($0)) }
        }
        return host
    }
}
