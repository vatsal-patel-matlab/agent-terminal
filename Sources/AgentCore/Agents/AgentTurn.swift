import Foundation

/// One prompt, what the agent did for it, and its answer.
public struct AgentTurn: Equatable, Sendable, Identifiable {
    public enum State: Equatable, Sendable {
        case working, finished, failed, interrupted
    }

    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date?
    /// Missing when the turn began before the app was listening.
    public var prompt: String?
    public var steps: [ActivityLog.Entry] = []
    public var reply: String?
    public var state = State.working

    /// Oldest first. `open` are the tools that run now.
    static func turns(_ entries: [ActivityLog.Entry], open: [ActivityLog.Entry]) -> [AgentTurn] {
        var turns: [AgentTurn] = []
        for entry in entries + open {
            if entry.mark == .started {
                turns.append(AgentTurn(id: entry.id, startedAt: entry.at, prompt: entry.message))
                continue
            }
            if turns.isEmpty { turns.append(AgentTurn(id: entry.id, startedAt: entry.startedAt)) }
            turns[turns.count - 1].take(entry)
        }
        return turns
    }

    private mutating func take(_ entry: ActivityLog.Entry) {
        switch entry.mark {
        case .finished:
            state = .finished
            reply = entry.message ?? reply
        case .failed:
            state = .failed
        case .interrupted:
            state = .interrupted
        case .started, nil:
            // Background work can go on after the first answer.
            state = .working
            endedAt = nil
            steps.append(entry)
            return
        }
        endedAt = entry.at
    }
}
