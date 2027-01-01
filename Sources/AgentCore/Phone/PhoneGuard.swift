import Darwin
import Foundation

/// Which phone session sent a hook. The guard hook also waits for a yes or no.
public struct PhoneHookMark: Equatable, Sendable {
    public var token: String
    public var isGuard: Bool

    public init(token: String, isGuard: Bool) {
        self.token = token
        self.isGuard = isGuard
    }
}

/// The second lock of a phone session. It can only deny. The sandbox must hold without it.
public enum PhoneGuard {
    static let githubDomains = ["github.com", "githubusercontent.com"]

    private static let shellTools: Set<String> = ["Bash", "Monitor"]
    private static let editTools: Set<String> = ["Edit", "Write", "NotebookEdit"]
    private static let fetchTool = "WebFetch"
    private static let otherTools: Set<String> = [
        "Read", "Glob", "Grep", "LS", "WebSearch", ToolName.helper, "TodoWrite", "ToolSearch", "Skill",
        "Task", "TaskCreate", "TaskGet", "TaskList", "TaskUpdate", "TaskOutput", "TaskStop",
        ToolName.question, "EnterPlanMode", ToolName.plan, "BashOutput", "KillShell",
    ]

    private static let unreadable = "The app could not read this step, so it was blocked."
    private static let noPush = "A phone session cannot push or use gh. The user makes the pull request in the app."
    private static let noGitHub = "A phone session cannot open GitHub."
    private static let outside = "A phone session can only change files in its own worktree."
    private static let protected = "A phone session cannot change Git data or Claude settings."

    /// Why this tool call is blocked. Nil means no objection; Claude's own permission check still follows.
    public static func denial(body: Data, worktree: String) -> String? {
        guard let fields = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let tool = fields["tool_name"] as? String, !tool.isEmpty,
              let folder = fields["cwd"] as? String, folder.hasPrefix("/")
        else { return unreadable }
        if otherTools.contains(tool) { return nil }
        let input = fields["tool_input"] as? [String: Any] ?? [:]
        if shellTools.contains(tool) { return commandDenial(input) }
        if editTools.contains(tool) { return editDenial(input, folder: folder, worktree: worktree) }
        if tool == fetchTool { return fetchDenial(input["url"]) }
        return "This tool is off in a phone session."
    }

    /// Empty means no objection.
    public static func reply(_ denial: String?) -> Data {
        guard let denial else { return Data() }
        let output = [
            "hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": denial,
        ]
        // An empty reply would let the call through, so a failure here still denies.
        return (try? JSONEncoder().encode(["hookSpecificOutput": output])) ?? Data(
            #"{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny"}}"#.utf8
        )
    }

    // MARK: Commands

    private static func commandDenial(_ input: [String: Any]) -> String? {
        if let flag = input["dangerouslyDisableSandbox"], !(flag is NSNull), flag as? Bool != false {
            return "A phone session cannot run commands outside the sandbox."
        }
        guard let command = input["command"] as? String else { return unreadable }
        return mayReachGitHub(command) ? noPush : nil
    }

    /// Looks at words, not at real shell rules, so it also stops harmless commands such as `git stash push`.
    private static func mayReachGitHub(_ command: String) -> Bool {
        let programs = words(of: command).map { $0.split(separator: "/").last.map(String.init) ?? $0 }
        if programs.contains("gh") { return true }
        if programs.contains(where: { ["git-push", "git-send-pack", "git-http-push"].contains($0) }) { return true }
        return programs.contains { $0 == "git" || $0.hasPrefix("git-") }
            && programs.contains { ["push", "send-pack", "http-push"].contains($0) }
    }

    /// Quotes and backslashes vanish first, because the shell reads `pu""sh` as `push`.
    private static func words(of command: String) -> [String] {
        let joined = command.replacingOccurrences(of: "\\\r\n", with: "").replacingOccurrences(of: "\\\n", with: "")
        let plain: String.UnicodeScalarView = joined.unicodeScalars.filter { !"'\"\\".unicodeScalars.contains($0) }
        return plain
            .split { $0.properties.isWhitespace || ";&|(){}[]<>`$=,!:".unicodeScalars.contains($0) }
            // The Mac's file system also finds `GIT`.
            .map { String($0).lowercased() }
    }

    // MARK: Files

    private static func editDenial(_ input: [String: Any], folder: String, worktree: String) -> String? {
        let paths = ["file_path", "notebook_path"].compactMap { input[$0] }
        guard !paths.isEmpty, let root = realPath(worktree), root != "/" else { return unreadable }
        for path in paths {
            guard let path = path as? String, !path.isEmpty, !path.hasPrefix("~"), !path.contains("\0") else {
                return unreadable
            }
            let full = path.hasPrefix("/") ? path : folder + "/" + path
            // `..` after a link means two different files, so both ways of reading the path must be fine.
            for spelling in [full, withoutDots(full)] {
                guard let real = realPath(spelling), real.hasPrefix(root + "/") else { return outside }
                if isProtected(real.dropFirst(root.count + 1)) { return protected }
            }
        }
        return nil
    }

    private static func isProtected(_ relative: Substring) -> Bool {
        let parts = relative.unicodeScalars.split(separator: "/").map { part -> String in
            // Mac file systems can ignore hidden characters in a name, and see some letters as the same.
            let shown = part.filter { !$0.properties.isDefaultIgnorableCodePoint }
            return String(String.UnicodeScalarView(shown)).precomposedStringWithCompatibilityMapping.lowercased()
        }
        if parts.contains(".git") { return true }
        return zip(parts, parts.dropFirst()).contains { folder, name in
            folder == ".claude" && (name == "hooks" || name.hasPrefix("settings"))
        }
    }

    private static func withoutDots(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/") where part != "." {
            if part == ".." {
                _ = parts.popLast()
            } else {
                parts.append(part)
            }
        }
        return "/" + parts.joined(separator: "/")
    }

    /// The place on disk, also for a file that does not exist yet. Nil when that is not certain.
    static func realPath(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        var existing = path
        var missing: [String] = []
        while true {
            if let found = realpath(existing, nil) {
                defer { free(found) }
                guard !missing.contains("..") else { return nil }
                let base = String(cString: found)
                return missing.isEmpty ? base : (base == "/" ? "" : base) + "/" + missing.joined(separator: "/")
            }
            var info = stat()
            // Something is there but leads nowhere, such as a broken link. Writing would follow it.
            guard lstat(existing, &info) != 0, existing != "/" else { return nil }
            missing.insert((existing as NSString).lastPathComponent, at: 0)
            existing = (existing as NSString).deletingLastPathComponent
        }
    }

    // MARK: Web

    private static func fetchDenial(_ url: Any?) -> String? {
        // Other programs read these characters in a different way than we do, so the host is not certain.
        guard let text = url as? String,
              text.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 32 && $0 != "\\" }),
              var host = URLComponents(string: text)?.host?.lowercased(), !host.isEmpty,
              host.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 32 && $0 != "%" })
        else { return "The app could not read this address, so it was blocked." }
        while host.hasSuffix(".") { host.removeLast() }
        return githubDomains.contains { host == $0 || host.hasSuffix("." + $0) } ? noGitHub : nil
    }
}
