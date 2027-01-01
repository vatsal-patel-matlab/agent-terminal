import Foundation

/// Claude tells its context and limits only to the status line command. Ours sends a copy to the app
/// and then runs the user's own command, which is kept inside ours, so Disconnect can put it back.
public enum ClaudeStatusLine {
    /// What a settings file has now.
    public enum Kind: String, Equatable, Sendable {
        case none
        /// The user's own command.
        case own
        /// Ours, where there was none before.
        case added
        /// Ours, around the user's own command.
        case wrapped
        /// Not understood, or ours after somebody edited it. Never changed.
        case unknown
    }

    static let marker = "agent-terminal-status"
    static let requestPath = "/\(marker)"
    /// A later version must still read what this one wrote, so the start and the end never change.
    private static let start = "agent_terminal_line='"
    private static let end = " # \(marker)"

    /// `original` is the user's own command, or empty when there is none.
    public static func command(running original: String) -> String {
        "agent_terminal_line=\(ShellWord.quoted(original)); "
            + (original.isEmpty ? contextOnly : copyAndRun) + end
    }

    /// The user's own command, empty when there was none. Nil when `command` is not ours as we wrote it.
    static func original(in command: String) -> String? {
        guard command.hasPrefix(start), command.hasSuffix(end) else { return nil }
        let scalars = Array(command.unicodeScalars.dropFirst(start.unicodeScalars.count))
        var original = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            guard scalars[index] == "'" else {
                original.append(scalars[index])
                index += 1
                continue
            }
            // `ShellWord.quoted` writes a quote or a backslash as '\X'. Any other quote ends the word.
            guard index + 3 < scalars.count, scalars[index + 1] == "\\", scalars[index + 3] == "'" else {
                return scalars[(index + 1)...].starts(with: "; ".unicodeScalars) ? String(original) : nil
            }
            original.append(scalars[index + 2])
            index += 4
        }
        return nil
    }

    private static let appIsThere =
        "[ -S \"$\(AgentTerminalHook.socketEnvironmentKey)\" ] && [ -n \"$\(AgentTerminalHook.paneEnvironmentKey)\" ]"

    /// Passes its input on unchanged. The copy goes in the background and holds no output open, so nothing waits for it.
    /// The x keeps newlines at the end, which the shell would drop.
    private static let sendCopy = "{ agent_terminal_input=$(/bin/cat; printf x);"
        + " agent_terminal_input=${agent_terminal_input%x};"
        + " { printf %s \"$agent_terminal_input\""
        + " | \(ClaudeHooks.curl("--max-time 2", path: requestPath)); } >/dev/null 2>&1 &"
        + " printf %s \"$agent_terminal_input\" 2>/dev/null; }"

    /// `eval` keeps the shell and the exit code, and a syntax error in the user's command stays inside it.
    private static let copyAndRun = "if \(appIsThere); then \(sendCopy) | eval \"$agent_terminal_line\";"
        + " else eval \"$agent_terminal_line\"; fi"

    /// A quote inside JSON text always has a backslash, so these names match only real fields.
    /// The groups inside go first, and then only the numbers of the context itself are left.
    private static let contextOnly = "if \(appIsThere); then \(sendCopy) | /usr/bin/tr -d ' \\n'"
        + " | LC_ALL=C /usr/bin/sed -n -e 's/.*\"context_window\":{//' -e 't found' -e d -e ':found'"
        + " -e ':inner' -e 's/{[^{}]*}//g' -e 't inner' -e 's/}.*//' -e 's/.*\"used_percentage\":\\([0-9][0-9]*\\).*/Context \\1%/p'; fi"

    /// Part of the script in `ClaudeHooks`, which gives it `wrap` and `unwrap`.
    static let script = """
    function statusKind(obj) {
      var line = obj.statusLine;
      if (line === undefined) return 'none';
      if (typeof line !== 'object' || line === null || line.type !== 'command') return 'unknown';
      if (typeof line.command !== 'string' || line.command.trim() === '') return 'unknown';
      var original = unwrap(line.command);
      if (typeof original === 'string') return original === '' ? 'added' : 'wrapped';
      return line.command.indexOf(statusMarker) === -1 ? 'own' : 'unknown';
    }
    function connectStatus(obj) {
      var kind = statusKind(obj);
      if (kind === 'unknown') return obj;
      if (kind === 'none') {
        obj.statusLine = { type: 'command', command: wrap('') };
        return obj;
      }
      var original = kind === 'own' ? obj.statusLine.command : unwrap(obj.statusLine.command);
      var command = wrap(original);
      if (unwrap(command) === original) obj.statusLine.command = command;
      return obj;
    }
    function stripStatus(obj) {
      var kind = statusKind(obj);
      if (kind === 'added') delete obj.statusLine;
      if (kind === 'wrapped') obj.statusLine.command = unwrap(obj.statusLine.command);
      return obj;
    }
    function statusReport(obj) {
      var before = JSON.stringify(obj);
      var kind = statusKind(obj);
      return { kind: kind, current: JSON.stringify(connectStatus(obj)) === before };
    }
    """
}
