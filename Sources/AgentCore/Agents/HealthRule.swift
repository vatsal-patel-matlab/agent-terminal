import Foundation

public struct HealthNote: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case quiet, longCommand, sameError, usageLimit, notSignedIn, serverProblem, stoppedWithError
    }

    public var kind: Kind
    public var text: String

    public init(kind: Kind, text: String) {
        self.kind = kind
        self.text = text
    }
}

/// Activity, status and time in; one careful note or none out. Never stops or prompts.
public struct HealthRule: Equatable, Sendable {
    public static let quietAfter: TimeInterval = 5 * 60
    public static let commandAfter: TimeInterval = 5 * 60
    public static let sameErrorLimit = 3

    private struct OpenTool: Equatable, Sendable {
        var command: String?
        var background: Bool
        var at: Date
    }

    private struct Failure: Equatable, Sendable {
        var tool: String
        var key: String
    }

    private var lastEventAt: Date?
    private var openTools: [String: OpenTool] = [:]
    private var helperAt: Date?
    private var failures: [Failure] = []
    private var interrupted = false
    private var failureKind: String?
    private var notified: Set<HealthNote.Kind> = []

    public init() {}

    public mutating func event(at time: Date) {
        lastEventAt = time
    }

    public mutating func toolStarted(
        id: String? = nil, tool: String, command: String?, background: Bool, at time: Date
    ) {
        openTools[id ?? tool] = OpenTool(command: command, background: background, at: time)
        lastEventAt = time
        interrupted = false
        if tool == "Agent" { helperAt = time }
    }

    public mutating func toolEnded(id: String? = nil, tool: String, at time: Date) {
        openTools[id ?? tool] = nil
        lastEventAt = time
        if tool == "Agent" { helperAt = nil }
        if failures.last?.tool == tool { failures = [] }
    }

    public mutating func helperStarted(at time: Date) {
        helperAt = time
        lastEventAt = time
    }

    public mutating func helperEnded(at time: Date) {
        helperAt = nil
        lastEventAt = time
    }

    public mutating func toolFailed(id: String? = nil, tool: String, error: String, at time: Date) {
        openTools[id ?? tool] = nil
        lastEventAt = time
        interrupted = false
        let key = ToolStep.errorKey(error)
        if failures.last?.tool == tool, failures.last?.key == key {
            failures.append(Failure(tool: tool, key: key))
        } else {
            failures = [Failure(tool: tool, key: key)]
        }
    }

    public mutating func interrupted(at time: Date) {
        interrupted = true
        openTools = [:]
        helperAt = nil
        failures = []
        lastEventAt = time
    }

    public mutating func failed(kind: String?, at time: Date) {
        failureKind = kind ?? ""
        lastEventAt = time
        openTools = [:]
        helperAt = nil
    }

    public mutating func turnStarted(at time: Date) {
        failureKind = nil
        failures = []
        interrupted = false
        lastEventAt = time
        notified = []
    }

    /// The Mac slept, or Claude waited for the user. Every clock starts again at `time`.
    public mutating func woke(at time: Date) {
        lastEventAt = time
        if helperAt != nil { helperAt = time }
        for key in openTools.keys {
            if var tool = openTools[key] {
                tool.at = time
                openTools[key] = tool
            }
        }
    }

    public func note(status: AgentStatus, now: Date) -> HealthNote? {
        if status == .failed {
            return Self.failureNote(failureKind)
        }
        guard status == .working, !interrupted else { return nil }
        if failures.count >= Self.sameErrorLimit {
            return HealthNote(kind: .sameError, text: "The same error \(Self.sameErrorLimit) times in a row")
        }
        if let command = longCommand(now: now) { return command }
        return quiet(now: now)
    }

    /// One silent notification per note and turn. StopFailure already has its own alert.
    public mutating func notification(status: AgentStatus, now: Date, looking: Bool) -> HealthNote? {
        guard !looking, status != .failed else { return nil }
        guard let note = note(status: status, now: now) else { return nil }
        return notified.insert(note.kind).inserted ? note : nil
    }

    private func longCommand(now: Date) -> HealthNote? {
        let running = openTools.values
            .filter { !$0.background && $0.command?.isEmpty == false }
            .min { $0.at < $1.at }
        guard let running, let command = running.command else { return nil }
        let elapsed = now.timeIntervalSince(running.at)
        guard elapsed >= Self.commandAfter else { return nil }
        let shown = VisibleText.show(command)
        return HealthNote(kind: .longCommand, text: "`\(shown)` has run for \(Self.minutesPhrase(elapsed))")
    }

    private func quiet(now: Date) -> HealthNote? {
        guard openTools.isEmpty, helperAt == nil, let lastEventAt else { return nil }
        let elapsed = now.timeIntervalSince(lastEventAt)
        guard elapsed >= Self.quietAfter else { return nil }
        return HealthNote(kind: .quiet, text: "Quiet for \(Self.minutesPhrase(elapsed))")
    }

    private static func failureNote(_ kind: String?) -> HealthNote {
        switch kind {
        case "rate_limit":
            return HealthNote(kind: .usageLimit, text: "Usage limit reached")
        case "authentication_failed":
            return HealthNote(kind: .notSignedIn, text: "Not signed in")
        case "server_error":
            return HealthNote(kind: .serverProblem, text: "Claude's servers had a problem")
        default:
            return HealthNote(kind: .stoppedWithError, text: "Claude stopped with an error")
        }
    }

    private static func minutesPhrase(_ interval: TimeInterval) -> String {
        let value = max(1, Int(interval / 60))
        return value == 1 ? "1 minute" : "\(value) minutes"
    }
}
