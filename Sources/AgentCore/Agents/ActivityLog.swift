import Foundation

/// What each pane's agent did. Holds no status; that stays in AgentStore.
public struct ActivityLog: Equatable, Sendable {
    public static let entryLimit = 500
    public static let pulseSlots = 40
    public static let slotSeconds: TimeInterval = 30
    public static let windowSeconds: TimeInterval = 20 * 60

    /// Lowest row of the plan table wins. Failure is last, so it wins.
    public enum Pulse: Int, Equatable, Sendable, Comparable {
        case quiet = 0, read = 1, run = 2, edit = 3, wait = 4, fail = 5

        public static func < (lhs: Pulse, rhs: Pulse) -> Bool { lhs.rawValue < rhs.rawValue }

        public static func from(_ kind: ToolStep.Kind) -> Pulse {
            switch kind {
            case .read, .search: return .read
            case .run, .web, .other, .agent: return .run
            case .edit: return .edit
            case .wait: return .wait
            case .fail: return .fail
            }
        }
    }

    /// Where a turn starts and how it ends.
    public enum Mark: Equatable, Sendable {
        case started, finished, failed, interrupted
    }

    public struct Entry: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var at: Date
        public var startedAt: Date
        public var kind: ToolStep.Kind
        public var text: String
        public var durationMs: Int?
        public var toolUseID: String?
        public var agentID: String?
        public var indent: Int
        public var open: Bool
        public var grouped: [Entry]
        public var command: String?
        public var errorKey: String?
        public var isStatus: Bool
        public var mark: Mark?
        /// The prompt of a started turn, or Claude's answer at its end. In memory only, never logged.
        public var message: String?

        public init(
            id: UUID = UUID(), at: Date, startedAt: Date? = nil, kind: ToolStep.Kind, text: String,
            durationMs: Int? = nil, toolUseID: String? = nil, agentID: String? = nil, indent: Int = 0,
            open: Bool = false, grouped: [Entry] = [], command: String? = nil, errorKey: String? = nil,
            isStatus: Bool = false, mark: Mark? = nil, message: String? = nil
        ) {
            self.id = id
            self.at = at
            self.startedAt = startedAt ?? at
            self.kind = kind
            self.text = text
            self.durationMs = durationMs
            self.toolUseID = toolUseID
            self.agentID = agentID
            self.indent = indent
            self.open = open
            self.grouped = grouped
            self.command = command
            self.errorKey = errorKey
            self.isStatus = isStatus
            self.mark = mark
            self.message = message
        }
    }

    public struct WaitSpan: Equatable, Sendable {
        public var start: Date
        public var end: Date
    }

    public struct PaneActivity: Equatable, Sendable {
        public var entries: [Entry] = []
        public var open: [String: Entry] = [:]
        public var waits: [WaitSpan] = []
        public var lastEventAt: Date?
        public var waitingSince: Date?
        /// The last turn ended with Stop, not with Esc or an error.
        public var finishedLastTurn = false
    }

    private var panes: [PaneID: PaneActivity] = [:]

    public init() {}

    public func activity(of pane: PaneID) -> PaneActivity {
        panes[pane] ?? PaneActivity()
    }

    public mutating func remove(pane: PaneID) {
        panes[pane] = nil
    }

    public mutating func apply(pane: PaneID, event: HookEvent, at now: Date, worktree: String?) {
        var paneState = panes[pane] ?? PaneActivity()
        paneState.lastEventAt = now
        noteTurn(&paneState, event: event)
        switch event.kind {
        case .userPromptSubmit:
            endWait(&paneState, at: now)
            addStatus(&paneState, at: now, text: "Task started", mark: .started, message: event.promptText.map(QueueText.withoutPasteMarks))
        case .preToolUse:
            startTool(&paneState, event: event, at: now, worktree: worktree)
        case .postToolUse:
            endWait(&paneState, at: now)
            endTool(&paneState, event: event, at: now, worktree: worktree, failed: false)
        case .postToolUseFailure:
            endWait(&paneState, at: now)
            endTool(&paneState, event: event, at: now, worktree: worktree, failed: true)
        case .permissionRequest(_, let mode):
            if mode != "dontAsk" { beginWait(&paneState, at: now) }
        case .notification(let type):
            if isWaitNotification(type) { beginWait(&paneState, at: now) }
        case .stop:
            endWait(&paneState, at: now)
            closeOpen(&paneState, at: now)
            addStatus(&paneState, at: now, text: "Finished", mark: .finished, message: event.lastMessage)
        case .stopFailure:
            endWait(&paneState, at: now)
            closeOpen(&paneState, at: now)
            addStatus(&paneState, at: now, text: "Failed", kind: .fail, mark: .failed)
        case .interrupt:
            endWait(&paneState, at: now)
            closeOpen(&paneState, at: now)
            addStatus(&paneState, at: now, text: "Interrupted", mark: .interrupted)
        case .sessionEnd:
            endWait(&paneState, at: now)
            closeOpen(&paneState, at: now)
        default:
            break
        }
        trim(&paneState)
        let cutoff = now.addingTimeInterval(-Self.windowSeconds)
        paneState.waits.removeAll { $0.end < cutoff }
        panes[pane] = paneState
    }

    public mutating func noteAnswered(pane: PaneID, at now: Date) {
        var paneState = panes[pane] ?? PaneActivity()
        paneState.lastEventAt = now
        endWait(&paneState, at: now)
        addStatus(&paneState, at: now, text: "Answered")
        panes[pane] = paneState
    }

    /// The conversation, oldest first.
    public func turns(of pane: PaneID) -> [AgentTurn] {
        let state = activity(of: pane)
        return AgentTurn.turns(state.entries, open: state.open.values.sorted { $0.startedAt < $1.startedAt })
    }

    public func pulse(of pane: PaneID, now: Date) -> [Pulse] {
        var slots = Array(repeating: Pulse.quiet, count: Self.pulseSlots)
        let start = now.addingTimeInterval(-Self.windowSeconds)
        let paneState = activity(of: pane)
        for entry in paneState.entries {
            paint(&slots, start: start, from: entry.startedAt, to: entry.at, pulse: Pulse.from(entry.kind))
        }
        for open in paneState.open.values {
            paint(&slots, start: start, from: open.startedAt, to: now, pulse: Pulse.from(open.kind))
        }
        for wait in paneState.waits {
            paint(&slots, start: start, from: wait.start, to: wait.end, pulse: .wait)
        }
        if let waiting = paneState.waitingSince {
            paint(&slots, start: start, from: waiting, to: now, pulse: .wait)
        }
        return slots
    }

    public func openTools(of pane: PaneID) -> [Entry] {
        Array(activity(of: pane).open.values)
    }

    private func noteTurn(_ pane: inout PaneActivity, event: HookEvent) {
        guard event.isMainAgent else { return }
        switch event.kind {
        case .stop: pane.finishedLastTurn = true
        case .userPromptSubmit, .stopFailure, .interrupt: pane.finishedLastTurn = false
        default: break
        }
    }

    private func startTool(_ pane: inout PaneActivity, event: HookEvent, at now: Date, worktree: String?) {
        if case .preToolUse(let name) = event.kind, name == ToolName.question {
            beginWait(&pane, at: now)
            return
        }
        if event.tool.name == ToolName.helper, event.agentID == nil {
            addStatus(&pane, at: now, text: "Asked a helper agent", kind: .agent, toolUseID: event.tool.useID)
            return
        }
        let line = ToolStep.line(from: event, worktree: worktree, finished: false, failed: false)
        let id = event.tool.useID ?? UUID().uuidString
        pane.open[id] = Entry(
            at: now, startedAt: now, kind: line.kind, text: line.text, toolUseID: id,
            agentID: event.agentID, indent: event.agentID == nil ? 0 : 1, open: true, command: line.command
        )
    }

    private func endTool(
        _ pane: inout PaneActivity, event: HookEvent, at now: Date, worktree: String?, failed: Bool
    ) {
        let line = ToolStep.line(from: event, worktree: worktree, finished: true, failed: failed)
        let id = event.tool.useID
        // The helper already has its line from the start.
        if !failed, event.tool.name == ToolName.helper, let id,
           let index = pane.entries.lastIndex(where: { $0.toolUseID == id }) {
            pane.entries[index].durationMs = event.tool.durationMs
            return
        }
        let started = id.flatMap { pane.open[$0]?.startedAt } ?? now
        if let id { pane.open[id] = nil }
        pane.entries.append(Entry(
            at: now, startedAt: started, kind: failed ? .fail : line.kind, text: line.text,
            durationMs: event.tool.durationMs, toolUseID: id, agentID: event.agentID,
            indent: event.agentID == nil ? 0 : 1, command: line.command,
            errorKey: failed ? ToolStep.errorKey(event.tool.error) : nil
        ))
    }

    private func closeOpen(_ pane: inout PaneActivity, at now: Date) {
        for open in pane.open.values {
            var ended = open
            ended.open = false
            ended.at = now
            pane.entries.append(ended)
        }
        pane.open = [:]
    }

    private func beginWait(_ pane: inout PaneActivity, at now: Date) {
        if pane.waitingSince == nil {
            pane.waitingSince = now
            addStatus(&pane, at: now, text: "Waiting for you", kind: .wait)
        }
    }

    private func endWait(_ pane: inout PaneActivity, at now: Date) {
        guard let started = pane.waitingSince else { return }
        pane.waits.append(WaitSpan(start: started, end: now))
        pane.waitingSince = nil
    }

    private func addStatus(
        _ pane: inout PaneActivity, at now: Date, text: String, kind: ToolStep.Kind = .other,
        toolUseID: String? = nil, mark: Mark? = nil, message: String? = nil
    ) {
        pane.entries.append(Entry(
            at: now, kind: kind, text: text, toolUseID: toolUseID, isStatus: true, mark: mark,
            message: message.flatMap(Self.kept)
        ))
    }

    private static func kept(_ message: String) -> String? {
        let text = VisibleText.show(message.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !text.isEmpty else { return nil }
        return text.count > QueueText.promptLimit ? text.prefix(QueueText.promptLimit) + "…" : text
    }

    private func trim(_ pane: inout PaneActivity) {
        if pane.entries.count > Self.entryLimit {
            pane.entries.removeFirst(pane.entries.count - Self.entryLimit)
        }
    }

    /// Steps of the same kind in a row become one.
    public static func grouped(_ entries: [Entry]) -> [Entry] {
        var result: [Entry] = []
        for entry in entries {
            if var last = result.last, canGroup(last, entry) {
                if last.grouped.isEmpty { last.grouped = [last] }
                last.grouped.append(entry)
                last.text = groupedText(kind: last.kind, count: last.grouped.count)
                last.open = last.open || entry.open
                result[result.count - 1] = last
            } else {
                result.append(entry)
            }
        }
        return result
    }

    private static func canGroup(_ last: Entry, _ entry: Entry) -> Bool {
        !last.isStatus && !entry.isStatus && last.kind == entry.kind
            && last.indent == entry.indent && last.agentID == entry.agentID
    }

    private static func groupedText(kind: ToolStep.Kind, count: Int) -> String {
        switch kind {
        case .read: return "Read \(count) files"
        case .search: return "Searched \(count) times"
        case .edit: return "Edited \(count) files"
        case .run: return "Ran \(count) commands"
        case .web: return "Used the web \(count) times"
        case .agent: return "Asked \(count) helper agents"
        case .fail: return "\(count) steps failed"
        default: return "Used a tool \(count) times"
        }
    }

    private func paint(
        _ slots: inout [Pulse], start: Date, from: Date, to: Date, pulse: Pulse
    ) {
        let windowEnd = start.addingTimeInterval(Self.windowSeconds)
        let fromClamped = max(from, start)
        let toClamped = min(to, windowEnd)
        guard fromClamped <= toClamped else { return }
        let first = slotIndex(fromClamped, start: start)
        let last = slotIndex(toClamped, start: start)
        for index in first...last {
            slots[index] = max(slots[index], pulse)
        }
    }

    private func slotIndex(_ time: Date, start: Date) -> Int {
        let raw = Int(time.timeIntervalSince(start) / Self.slotSeconds)
        return min(Self.pulseSlots - 1, max(0, raw))
    }

    private func isWaitNotification(_ type: String?) -> Bool {
        type == "permission_prompt" || type == "elicitation_dialog" || type == "elicitation_url_dialog"
    }
}
