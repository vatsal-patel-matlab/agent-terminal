import Foundation

/// The limits that a phone session's Claude starts with.
public enum PhoneClaudeSettings {
    /// The JSON for `--settings`. Nil when a path or the token is not safe to use.
    public static func file(token: String, worktree: String, gitFolder: String, privateFolder: String) -> Data? {
        let isPlainToken = !token.isEmpty && token.unicodeScalars.allSatisfy {
            $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || $0 == "-")
        }
        guard isPlainToken, [worktree, gitFolder, privateFolder].allSatisfy(isUsable) else { return nil }
        let settings: [String: Any] = [
            "disableAutoMode": "disable",
            // A skill's own commands run without the guard hook.
            "disableSkillShellExecution": true,
            "permissions": permissions(worktree: worktree, gitFolder: gitFolder, privateFolder: privateFolder),
            "sandbox": sandbox(worktree: worktree, gitFolder: gitFolder, privateFolder: privateFolder),
            "hooks": hooks(token: token),
        ]
        return try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys])
    }

    /// Empty setting sources: rules and hooks in the user's or the project's files cannot widen the limits.
    public static func command(settingsPath: String, instructionsPath: String?) -> String? {
        guard isUsable(settingsPath), instructionsPath.map(isUsable) ?? true else { return nil }
        // `command` skips a shell alias named claude.
        var text = "command claude --settings \(quoted(settingsPath)) --setting-sources ''"
            + " --strict-mcp-config --permission-mode manual"
        if let instructionsPath {
            text += " --append-system-prompt-file \(quoted(instructionsPath))"
        }
        return text
    }

    /// Why a phone session will not start with the user's own settings. Nil when it may start.
    public static func refusal(userSettings: Data?) -> String? {
        guard let userSettings else { return nil }
        let unreadable = "Your Claude settings file cannot be read. Fix ~/.claude/settings.json first."
        guard let settings = (try? JSONSerialization.jsonObject(with: userSettings)) as? [String: Any] else {
            return unreadable
        }
        guard let sandbox = settings["sandbox"] else { return nil }
        guard let sandbox = sandbox as? [String: Any] else { return unreadable }
        guard let excluded = sandbox["excludedCommands"] else { return nil }
        if let excluded = excluded as? [Any], excluded.isEmpty { return nil }
        return "Your Claude settings let some commands run outside the sandbox. "
            + "Remove \"excludedCommands\" from ~/.claude/settings.json first."
    }

    // MARK: Parts

    private static func permissions(worktree: String, gitFolder: String, privateFolder: String) -> [String: Any] {
        let hosts: [String] = githubHosts.map { "WebFetch(domain:\($0))" }
        // In these rules one more slash in front means "from the root of the disk".
        let files: [String] = [
            "Edit(/\(gitFolder)/**)", "Edit(/\(worktree)/.git)",
            "Edit(/\(privateFolder)/**)", "Read(/\(privateFolder)/**)",
        ]
        return ["disableBypassPermissionsMode": "disable", "deny": hosts + files]
    }

    private static func sandbox(worktree: String, gitFolder: String, privateFolder: String) -> [String: Any] {
        [
            "enabled": true,
            "failIfUnavailable": true,
            "allowUnsandboxedCommands": false,
            "autoAllowBashIfSandboxed": false,
            "enableWeakerNestedSandbox": false,
            "enableWeakerNetworkIsolation": false,
            "allowAppleEvents": false,
            "allowNestedUserNamespaces": false,
            "allowNewRepositories": false,
            "filesystem": [
                "disabled": false,
                "denyWrite": [
                    gitFolder, "\(worktree)/.git", privateFolder,
                    "\(worktree)/.claude/settings*.json", "\(worktree)/.claude/hooks",
                ],
                "denyRead": [privateFolder],
            ] as [String: Any],
            "network": [
                "strictAllowlist": true,
                "allowedDomains": [String](),
                "deniedDomains": githubHosts,
                "allowAllUnixSockets": false,
                "allowLocalBinding": false,
            ] as [String: Any],
            "credentials": [
                "files": denied(["~/.config/gh", "~/.git-credentials", "~/.netrc"], key: "path"),
                "envVars": denied(["GH_TOKEN", "GITHUB_TOKEN"], key: "name"),
            ],
        ]
    }

    private static func denied(_ values: [String], key: String) -> [[String: String]] {
        values.map { [key: $0, "mode": "deny"] }
    }

    private static var githubHosts: [String] {
        PhoneGuard.githubDomains.flatMap { [$0, "*.\($0)"] }
    }

    private static func hooks(token: String) -> [String: Any] {
        var hooks: [String: [[String: Any]]] = [:]
        for entry in ClaudeHooks.entries {
            let isGuard = entry.matcher == ToolName.everyToolExceptQuestion
            let mark = PhoneHookMark(token: token, isGuard: isGuard)
            var hook: [String: Any] = [
                "type": "command",
                "command": ClaudeHooks.command(canAnswer: entry.canAnswer, phone: mark),
                "timeout": isGuard ? ClaudeHooks.guardTimeout : entry.timeout,
            ]
            if isGuard { hook["onFailure"] = "block" }
            var group: [String: Any] = ["hooks": [hook]]
            if let matcher = entry.matcher { group["matcher"] = matcher }
            hooks[entry.event, default: []].append(group)
        }
        let display = ClaudeHooks.Entry(event: "MessageDisplay", matcher: nil)
        hooks[display.event] = [["hooks": [[
            "type": "command",
            "command": ClaudeHooks.command(canAnswer: false, phone: PhoneHookMark(token: token, isGuard: false)),
            "timeout": display.timeout,
            // Otherwise the terminal waits for this hook before it shows each batch of lines.
            "async": true,
        ] as [String: Any]]]]
        return hooks
    }

    private static func isUsable(_ path: String) -> Bool {
        path.hasPrefix("/") && path.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: return false
            default: return true
            }
        }
    }

    /// Quotes and backslashes go outside the quotes, because fish reads them differently inside.
    private static func quoted(_ path: String) -> String {
        let inner = path.unicodeScalars.map { $0 == "'" || $0 == "\\" ? "'\\\($0)'" : String($0) }.joined()
        return "'\(inner)'"
    }
}
