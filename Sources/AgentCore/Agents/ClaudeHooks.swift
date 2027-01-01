import Foundation
import JavaScriptCore

public enum ClaudeHooks {
    public enum State: Equatable, Sendable {
        case notConnected
        case connected
        case outdated
    }

    public enum Error: Swift.Error, Equatable {
        case notJSON
        case notAnObject
        case hooksWrongShape
    }

    public struct Entry: Equatable, Sendable {
        public let event: String
        public let matcher: String?
        /// This hook may wait for the user and passes the answer on to Claude.
        var canAnswer = false
        /// Claude reads what the app replies, as facts about this terminal. It cannot decide anything.
        var givesContext = false

        public var command: String { ClaudeHooks.command(canAnswer: canAnswer, givesContext: givesContext) }
        /// Longer than curl waits, so curl always ends first and Claude sees no error.
        var timeout: Int { canAnswer ? 600 : 5 }
    }

    /// Without the app, or after any error, it prints nothing. Claude then goes on as usual.
    static func command(canAnswer: Bool, givesContext: Bool = false) -> String {
        let limits = canAnswer
            ? "--fail --connect-timeout 2 --max-time 590 -H \"\(AgentTerminalHook.canAnswerHeader): 1\""
            : "\(givesContext ? "--fail" : "-o /dev/null") --max-time 2"
        return "[ -S \(socket) ] && \(curl(limits, path: AgentTerminalHook.requestPath)) 2>/dev/null || true"
    }

    /// Sends its input to the app, for the pane it runs in.
    static func curl(_ limits: String, path: String) -> String {
        "/usr/bin/curl -q -s --noproxy '*' \(limits) --unix-socket \(socket)"
            + " -H \"\(AgentTerminalHook.paneHeader): $\(AgentTerminalHook.paneEnvironmentKey)\" -H \"Expect:\""
            + " --data-binary @- http://localhost\(path)"
    }

    private static let socket = "\"$\(AgentTerminalHook.socketEnvironmentKey)\""

    public static let entries: [Entry] = [
        Entry(event: "SessionStart", matcher: nil, givesContext: true),
        Entry(event: "UserPromptSubmit", matcher: nil),
        Entry(event: "PreToolUse", matcher: ToolName.question, canAnswer: true),
        /// Every tool except the question. The short command cannot answer, so it can never allow or deny.
        Entry(event: "PreToolUse", matcher: ToolName.everyToolExceptQuestion, canAnswer: false),
        Entry(event: "PermissionRequest", matcher: nil, canAnswer: true),
        Entry(event: "PostToolUse", matcher: nil),
        Entry(event: "PostToolUseFailure", matcher: nil),
        Entry(event: "Notification", matcher: "permission_prompt|elicitation_dialog|elicitation_url_dialog"),
        Entry(event: "Stop", matcher: nil),
        Entry(event: "StopFailure", matcher: nil),
        Entry(event: "Interrupt", matcher: nil),
        Entry(event: "SessionEnd", matcher: nil),
    ]

    public static func state(of text: String) throws -> State {
        let ours = try run("JSON.stringify(ours(parseObject(input), marker))", input: text)
        guard let json = ours.toString(), let data = json.data(using: .utf8) else {
            throw Error.hooksWrongShape
        }
        let object = try JSONSerialization.jsonObject(with: data)
        guard let list = object as? [Any] else { throw Error.hooksWrongShape }
        let status = try statusReport(of: text)
        let hasOurStatus = status.kind == .added || status.kind == .wrapped
        if list.isEmpty { return hasOurStatus ? .outdated : .notConnected }
        return matchesExpected(list) && status.isCurrent ? .connected : .outdated
    }

    /// What the file has as its status line, and if Connect would leave that as it is.
    static func statusReport(of text: String) throws -> (kind: ClaudeStatusLine.Kind, isCurrent: Bool) {
        let report = try run("statusReport(parseObject(input))", input: text)
        let kind = report.forProperty("kind")?.toString().flatMap(ClaudeStatusLine.Kind.init(rawValue:))
        return (kind ?? .unknown, report.forProperty("current")?.toBool() ?? false)
    }

    public static func applyingConnection(to text: String) throws -> String {
        if try state(of: text) == .connected {
            return text
        }
        return try stringify("connectStatus(connect(parseObject(input), marker, entries))", input: text, original: text)
    }

    public static func removingConnection(from text: String) throws -> String {
        if try state(of: text) == .notConnected {
            return text
        }
        return try stringify("stripStatus(strip(parseObject(input), marker))", input: text, original: text)
    }

    private static func matchesExpected(_ list: [Any]) -> Bool {
        guard list.count == entries.count else { return false }
        var remaining = list
        for entry in entries {
            guard let index = remaining.firstIndex(where: { matches(entry, $0) }) else { return false }
            remaining.remove(at: index)
        }
        return remaining.isEmpty
    }

    private static func matches(_ entry: Entry, _ raw: Any) -> Bool {
        guard let item = dictionary(raw) else { return false }
        guard item["event"] as? String == entry.event else { return false }
        guard stringOrNil(item["matcher"]) == entry.matcher else { return false }
        guard item["command"] as? String == entry.command else { return false }
        guard item["type"] as? String == "command" else { return false }
        return intValue(item["timeout"]) == entry.timeout
    }

    private static func dictionary(_ raw: Any) -> [String: Any]? {
        if let item = raw as? [String: Any] {
            return item
        }
        guard let item = raw as? NSDictionary else { return nil }
        var result: [String: Any] = [:]
        for (key, value) in item {
            if let key = key as? String {
                result[key] = value
            }
        }
        return result
    }

    private static func stringOrNil(_ value: Any?) -> String? {
        if value is NSNull { return nil }
        return value as? String
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let number = value as? Int { return number }
        return nil
    }

    private static func stringify(_ expression: String, input: String, original: String) throws -> String {
        let value = try run(expression, input: input)
        guard let context = value.context else { throw Error.notJSON }
        context.setObject(value, forKeyedSubscript: "value" as NSString)
        guard let rendered = context.evaluateScript("JSON.stringify(value, null, 2)")?.toString() else {
            throw Error.notJSON
        }
        if original.hasSuffix("\n"), !rendered.hasSuffix("\n") {
            return rendered + "\n"
        }
        return rendered
    }

    private static func run(_ expression: String, input: String) throws -> JSValue {
        guard let context = JSContext() else {
            throw Error.notJSON
        }
        var thrown: String?
        context.exceptionHandler = { _, exception in
            thrown = exception?.toString()
        }
        context.evaluateScript(script)
        context.evaluateScript(ClaudeStatusLine.script)
        let wrap: @convention(block) (String) -> String = ClaudeStatusLine.command(running:)
        let unwrap: @convention(block) (String) -> String? = ClaudeStatusLine.original(in:)
        context.setObject(wrap, forKeyedSubscript: "wrap" as NSString)
        context.setObject(unwrap, forKeyedSubscript: "unwrap" as NSString)
        context.setObject(ClaudeStatusLine.marker, forKeyedSubscript: "statusMarker" as NSString)
        context.setObject(input, forKeyedSubscript: "input" as NSString)
        context.setObject(AgentTerminalHook.marker, forKeyedSubscript: "marker" as NSString)
        context.setObject(entryObjects, forKeyedSubscript: "entries" as NSString)
        guard thrown == nil else { throw mapError(thrown) }
        guard let value = context.evaluateScript(expression), thrown == nil else {
            throw mapError(thrown)
        }
        return value
    }

    private static var entryObjects: [[String: Any]] {
        entries.map { entry in
            var item: [String: Any] = ["event": entry.event, "command": entry.command, "timeout": entry.timeout]
            if let matcher = entry.matcher {
                item["matcher"] = matcher
            }
            return item
        }
    }

    private static func mapError(_ thrown: String?) -> Error {
        switch thrown {
        case "notAnObject": return .notAnObject
        case "hooksWrongShape": return .hooksWrongShape
        default: return .notJSON
        }
    }

    private static let script = """
    function parseObject(input) {
      var obj;
      try { obj = JSON.parse(input); }
      catch (e) { throw 'notJSON'; }
      if (typeof obj !== 'object' || obj === null || Array.isArray(obj)) throw 'notAnObject';
      if (obj.hooks !== undefined && obj.hooks !== null) {
        if (typeof obj.hooks !== 'object' || Array.isArray(obj.hooks)) throw 'hooksWrongShape';
        var names = Object.keys(obj.hooks);
        for (var i = 0; i < names.length; i++) {
          if (!Array.isArray(obj.hooks[names[i]])) throw 'hooksWrongShape';
        }
      }
      return obj;
    }
    function ours(obj, marker) {
      var result = [];
      if (!obj.hooks) return result;
      var names = Object.keys(obj.hooks);
      for (var i = 0; i < names.length; i++) {
        var list = obj.hooks[names[i]];
        for (var g = 0; g < list.length; g++) {
          var group = list[g];
          if (typeof group !== 'object' || group === null || Array.isArray(group) || !Array.isArray(group.hooks)) continue;
          for (var h = 0; h < group.hooks.length; h++) {
            var hook = group.hooks[h];
            if (typeof hook !== 'object' || hook === null || Array.isArray(hook)) continue;
            if (typeof hook.command !== 'string' || hook.command.indexOf(marker) === -1) continue;
            result.push({
              event: names[i],
              matcher: typeof group.matcher === 'string' ? group.matcher : null,
              command: hook.command,
              timeout: hook.timeout,
              type: hook.type
            });
          }
        }
      }
      return result;
    }
    function strip(obj, marker) {
      if (!obj.hooks) return obj;
      var names = Object.keys(obj.hooks);
      for (var i = 0; i < names.length; i++) {
        var name = names[i];
        var list = obj.hooks[name];
        var keptGroups = [];
        for (var g = 0; g < list.length; g++) {
          var group = list[g];
          if (typeof group !== 'object' || group === null || Array.isArray(group) || !Array.isArray(group.hooks)) {
            keptGroups.push(group);
            continue;
          }
          var keptHooks = [];
          for (var h = 0; h < group.hooks.length; h++) {
            var hook = group.hooks[h];
            if (typeof hook !== 'object' || hook === null || Array.isArray(hook) || typeof hook.command !== 'string' || hook.command.indexOf(marker) === -1) {
              keptHooks.push(hook);
            }
          }
          if (keptHooks.length === 0 && group.hooks.length !== 0) continue;
          group.hooks = keptHooks;
          keptGroups.push(group);
        }
        if (keptGroups.length === 0) delete obj.hooks[name];
        else obj.hooks[name] = keptGroups;
      }
      if (Object.keys(obj.hooks).length === 0) delete obj.hooks;
      return obj;
    }
    function connect(obj, marker, entries) {
      obj = strip(obj, marker);
      if (!obj.hooks) obj.hooks = {};
      for (var i = 0; i < entries.length; i++) {
        var event = entries[i].event;
        if (!obj.hooks[event]) obj.hooks[event] = [];
        var hook = { type: 'command', command: entries[i].command, timeout: entries[i].timeout };
        var group = { hooks: [hook] };
        if (typeof entries[i].matcher === 'string') {
          group = { matcher: entries[i].matcher, hooks: [hook] };
        }
        obj.hooks[event].push(group);
      }
      return obj;
    }
    """
}
