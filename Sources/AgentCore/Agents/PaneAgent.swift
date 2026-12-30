import Foundation

public enum PaneApplyOutcome: Equatable, Sendable {
    case changed(from: AgentStatus, to: AgentStatus)
    case unchanged
    case ignored(reason: String)
}

public struct PaneAgent: Equatable, Sendable {
    public enum Waiter: Equatable, Sendable {
        case main
        case subagent(String)
    }

    public private(set) var status: AgentStatus
    private var ownerSession: String?
    private var lastEndedSession: String?
    private var waiter: Waiter?

    public init(
        status: AgentStatus = .noAgent,
        ownerSession: String? = nil,
        lastEndedSession: String? = nil,
        waiter: Waiter? = nil
    ) {
        self.status = status
        self.ownerSession = ownerSession
        self.lastEndedSession = lastEndedSession
        self.waiter = waiter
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
            return applyTable(event, wasAlreadyOwner: false)
        case .useTable:
            return applyTable(event, wasAlreadyOwner: wasOwner)
        }
    }

    public mutating func apply(key: PaneKey) -> PaneApplyOutcome {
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
        case .noAgent, .ready, .working, .failed:
            return .unchanged
        }
    }

    public mutating func viewed() -> PaneApplyOutcome {
        if status == .done {
            return set(.ready)
        }
        return .unchanged
    }

    public mutating func agentProcessGone() -> PaneApplyOutcome {
        guard status != .noAgent else { return .unchanged }
        ownerSession = nil
        waiter = nil
        return set(.noAgent)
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
            return set(.working)
        case .preToolUse(let toolName):
            if toolName == "AskUserQuestion" {
                rememberWaiter(from: event)
                return set(.askingQuestion)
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
            waiter = nil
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
        if toolName == "AskUserQuestion" {
            rememberWaiter(from: event)
            return set(.askingQuestion)
        }
        rememberWaiter(from: event)
        return set(.waitingPermission)
    }

    private mutating func applyNotification(type: String?, event: HookEvent) -> PaneApplyOutcome {
        switch type {
        case "permission_prompt":
            if status.isWaitingOrAsking {
                return .unchanged
            }
            rememberWaiter(from: event)
            return set(.waitingPermission)
        case "elicitation_dialog", "elicitation_url_dialog":
            if status.isWaitingOrAsking {
                return .unchanged
            }
            rememberWaiter(from: event)
            return set(.askingQuestion)
        default:
            return .unchanged
        }
    }

    private mutating func applyPostToolUse(_ event: HookEvent) -> PaneApplyOutcome {
        if status.isWaitingOrAsking {
            if waiterMatches(event) {
                return set(.working)
            }
            return .unchanged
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
        if status.isWaitingOrAsking, isSubagentWaiter {
            return .unchanged
        }
        return set(.working)
    }

    private mutating func rememberWaiter(from event: HookEvent) {
        if status.isWaitingOrAsking {
            return
        }
        waiter = waiterIdentity(event)
    }

    private func waiterMatches(_ event: HookEvent) -> Bool {
        waiter == waiterIdentity(event)
    }

    private var isSubagentWaiter: Bool {
        if case .subagent = waiter { return true }
        return false
    }

    private func waiterIdentity(_ event: HookEvent) -> Waiter {
        if let agentID = event.agentID {
            return .subagent(agentID)
        }
        return .main
    }

    private mutating func set(_ new: AgentStatus) -> PaneApplyOutcome {
        let from = status
        if from.isWaitingOrAsking, !new.isWaitingOrAsking {
            waiter = nil
        }
        if from == new {
            return .unchanged
        }
        status = new
        return .changed(from: from, to: new)
    }
}
