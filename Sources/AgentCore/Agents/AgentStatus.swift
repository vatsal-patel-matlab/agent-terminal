import Foundation

public enum AgentStatus: Equatable, Sendable {
    case noAgent
    case ready
    case working
    case waitingPermission
    case askingQuestion
    case done
    case failed

    public var isMidTurn: Bool {
        switch self {
        case .working, .waitingPermission, .askingQuestion:
            return true
        case .noAgent, .ready, .done, .failed:
            return false
        }
    }

    /// Its turn is over, so a prompt can go in now.
    public var isReadyForPrompt: Bool {
        self == .ready || self == .done
    }

    public var isWaitingOrAsking: Bool {
        self == .waitingPermission || self == .askingQuestion
    }

    public var displayText: String? {
        switch self {
        case .noAgent: return nil
        case .ready: return "Ready"
        case .working: return "Working"
        case .waitingPermission: return "Waiting for permission"
        case .askingQuestion: return "Asking a question"
        case .done: return "Done"
        case .failed: return "Failed"
        }
    }

    public var logName: String {
        switch self {
        case .noAgent: return "noAgent"
        case .ready: return "ready"
        case .working: return "working"
        case .waitingPermission: return "waitingPermission"
        case .askingQuestion: return "askingQuestion"
        case .done: return "done"
        case .failed: return "failed"
        }
    }
}

public enum PaneKey: Equatable, Sendable {
    case submit
    case escape
    case digit
    case other
}
