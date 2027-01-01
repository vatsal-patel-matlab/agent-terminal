import Foundation

public enum PaneApplyOutcome: Equatable, Sendable {
    case changed(from: AgentStatus, to: AgentStatus)
    case unchanged
    case ignored(reason: String)
}

public struct PaneAgent: Equatable, Sendable {
    public enum Waiter: Hashable, Sendable {
        case main
        case subagent(String)
    }

    public private(set) var status: AgentStatus
    public private(set) var ownerSession: String?
    /// The account of the owner session.
    private var claudeFolder: String?
    private var lastEndedSession: String?
    /// Subagents can wait at the same time. The value is what each one waits for.
    private var waiters: [Waiter: AgentStatus] = [:]
    private var failureWasSeen = false
    /// True after a key or paste that is not Return, Esc or a Cmd key.
    public private(set) var hasUnsentText = false

    /// The conversation that is open here. Nil when its id is not a UUID, because then it cannot be opened again.
    var session: SavedSession? {
        ownerSession.flatMap(UUID.init(uuidString:)).map { SavedSession(id: $0, claudeFolder: claudeFolder) }
    }

    /// A result you have not looked at yet.
    public var isUnread: Bool {
        status == .done || (status == .failed && !failureWasSeen)
    }

    public init(
        status: AgentStatus = .noAgent,
        ownerSession: String? = nil,
        lastEndedSession: String? = nil,
        waiter: Waiter? = nil
    ) {
        self.status = status
        self.ownerSession = ownerSession
        self.lastEndedSession = lastEndedSession
        if let waiter {
            waiters[waiter] = status
        }
    }

    public mutating func apply(event: HookEvent) -> PaneApplyOutcome {
        if case .unknown = event.kind {
            return .ignored(reason: "unknown event")
        }
        let wasOwner = ownerSession == event.sessionID
        switch ownership(for: event) {
        case .ignore(let reason):
            return .ignored(reason: reason)
        case .takeOver:
            ownerSession = event.sessionID
            claudeFolder = event.claudeFolder
            return applyTable(event, wasAlreadyOwner: false)
        case .useTable:
            claudeFolder = event.claudeFolder ?? claudeFolder
            return applyTable(event, wasAlreadyOwner: wasOwner)
        }
    }

    public mutating func noteKey(_ key: PaneKey) {
        switch key {
        case .submit:
            hasUnsentText = false
        case .escape:
            break
        case .digit, .other:
            hasUnsentText = true
        }
    }

    public mutating func notePaste() {
        hasUnsentText = true
    }

    public mutating func apply(key: PaneKey) -> PaneApplyOutcome {
        noteKey(key)
        switch status {
        case .waitingPermission:
            switch key {
            case .submit, .escape, .digit:
                return set(.working)
            case .other:
                return .unchanged
            }
        case .askingQuestion:
            if key == .escape {
                return set(.working)
            }
            return .unchanged
        case .done:
            return set(.ready)
        case .failed:
            failureWasSeen = true
            return .unchanged
        case .noAgent, .ready, .working:
            return .unchanged
        }
    }

    public mutating func viewed() -> PaneApplyOutcome {
        failureWasSeen = status == .failed
        if status == .done {
            return set(.ready)
        }
        return .unchanged
    }

    public mutating func agentProcessGone() -> PaneApplyOutcome {
        guard status != .noAgent else { return .unchanged }
        ownerSession = nil
        return set(.noAgent)
    }

    /// The user answered in the app. `stillWaiting`: this agent has another request there.
    public mutating func answered(by agentID: String?, stillWaiting: Bool) -> PaneApplyOutcome {
        let waiter = identity(agentID)
        guard waiters[waiter] != nil, !stillWaiting else { return .unchanged }
        return remove(waiter)
    }

    private enum Ownership {
        case useTable
        case takeOver
        case ignore(String)
    }

    private func ownership(for event: HookEvent) -> Ownership {
        if ownerSession == event.sessionID {
            return .useTable
        }
        if ownerSession == nil {
            if case .sessionEnd = event.kind {
                return .ignore("sessionEnd with no owner")
            }
            if event.sessionID == lastEndedSession {
                switch event.kind {
                case .sessionStart, .userPromptSubmit:
                    return .takeOver
                default:
                    return .ignore("ended last session")
                }
            }
            return .takeOver
        }
        if case .sessionStart(let source) = event.kind, source == "clear" || source == "compact" {
            return .takeOver
        }
        let isStartOrPrompt: Bool
        switch event.kind {
        case .sessionStart, .userPromptSubmit:
            isStartOrPrompt = true
        default:
            isStartOrPrompt = false
        }
        if isStartOrPrompt, event.isMainAgent, !status.isMidTurn {
            return .takeOver
        }
        return .ignore("other session")
    }

    private mutating func applyTable(_ event: HookEvent, wasAlreadyOwner: Bool) -> PaneApplyOutcome {
        if isSubagentOnly(event.kind), !event.isMainAgent {
            return .unchanged
        }
        switch event.kind {
        case .sessionStart(let source):
            return applySessionStart(source: source, wasAlreadyOwner: wasAlreadyOwner)
        case .userPromptSubmit:
            hasUnsentText = false
            return set(.working)
        case .preToolUse(let toolName):
            if toolName == ToolName.question {
                return wait(.askingQuestion, event)
            }
            return .unchanged
        case .permissionRequest(let toolName, let permissionMode):
            return applyPermissionRequest(toolName: toolName, permissionMode: permissionMode, event: event)
        case .notification(let type):
            return applyNotification(type: type, event: event)
        case .postToolUse, .postToolUseFailure:
            return applyPostToolUse(event)
        case .stop(let hasBackgroundTasks):
            return applyStop(hasBackgroundTasks: hasBackgroundTasks)
        case .stopFailure:
            return set(.failed)
        case .interrupt:
            return set(.ready)
        case .sessionEnd:
            lastEndedSession = event.sessionID
            ownerSession = nil
            return set(.noAgent)
        case .unknown:
            return .unchanged
        }
    }

    private func isSubagentOnly(_ kind: HookEvent.Kind) -> Bool {
        switch kind {
        case .sessionStart, .userPromptSubmit, .stop, .stopFailure, .interrupt, .sessionEnd:
            return true
        default:
            return false
        }
    }

    private mutating func applySessionStart(source: String?, wasAlreadyOwner: Bool) -> PaneApplyOutcome {
        if source == "compact" {
            if status == .noAgent {
                return set(.ready)
            }
            return .unchanged
        }
        if source == "startup", wasAlreadyOwner, status.isMidTurn {
            return .unchanged
        }
        return set(.ready)
    }

    private mutating func applyPermissionRequest(
        toolName: String?,
        permissionMode: String?,
        event: HookEvent
    ) -> PaneApplyOutcome {
        if permissionMode == "dontAsk" {
            return .unchanged
        }
        if toolName == ToolName.question {
            return wait(.askingQuestion, event)
        }
        return wait(.waitingPermission, event)
    }

    private mutating func applyNotification(type: String?, event: HookEvent) -> PaneApplyOutcome {
        switch type {
        case "permission_prompt":
            if status.isWaitingOrAsking {
                return .unchanged
            }
            return wait(.waitingPermission, event)
        case "elicitation_dialog", "elicitation_url_dialog":
            if status.isWaitingOrAsking {
                return .unchanged
            }
            return wait(.askingQuestion, event)
        default:
            return .unchanged
        }
    }

    private mutating func applyPostToolUse(_ event: HookEvent) -> PaneApplyOutcome {
        if status.isWaitingOrAsking {
            let waiter = identity(event.agentID)
            return waiters[waiter] == nil ? .unchanged : remove(waiter)
        }
        if event.isMainAgent {
            return set(.working)
        }
        if status == .noAgent {
            return set(.working)
        }
        return .unchanged
    }

    private mutating func applyStop(hasBackgroundTasks: Bool) -> PaneApplyOutcome {
        if !hasBackgroundTasks {
            return set(.done)
        }
        return remove(.main)
    }

    private mutating func wait(_ status: AgentStatus, _ event: HookEvent) -> PaneApplyOutcome {
        waiters[identity(event.agentID)] = status
        return set(status)
    }

    /// Working again, unless another agent still waits.
    private mutating func remove(_ waiter: Waiter) -> PaneApplyOutcome {
        waiters[waiter] = nil
        if waiters.isEmpty { return set(.working) }
        return set(waiters.values.contains(.waitingPermission) ? .waitingPermission : .askingQuestion)
    }

    private func identity(_ agentID: String?) -> Waiter {
        agentID.map(Waiter.subagent) ?? .main
    }

    private mutating func set(_ new: AgentStatus) -> PaneApplyOutcome {
        let from = status
        if !new.isWaitingOrAsking {
            waiters = [:]
        }
        if from == new {
            return .unchanged
        }
        status = new
        failureWasSeen = false
        return .changed(from: from, to: new)
    }
}
