import AgentCore
import Foundation

/// Owns every pane's queue and the two timers. The only queue caller of `trySendPrompt`.
@MainActor
final class QueueController {
    private unowned let workspace: WorkspaceController
    private var queues: [PaneID: PromptQueue] = [:]
    private var timers: [PaneID: Timer] = [:]
    private var sessions: [PaneID: String] = [:]
    var onChange: (() -> Void)?
    var onPaused: ((PaneID, String) -> Void)?
    var onReadyToAlert: ((PaneID) -> Void)?

    init(workspace: WorkspaceController) {
        self.workspace = workspace
    }

    func queue(of pane: PaneID) -> PromptQueue {
        queues[pane] ?? PromptQueue()
    }

    var queuedCount: Int {
        queues.values.reduce(0) { $0 + $1.items.count }
    }

    var tabsWithQueue: Int {
        queues.values.filter { !$0.items.isEmpty }.count
    }

    func add(_ text: String, to pane: PaneID) -> QueueText.Problem? {
        var queue = queues[pane] ?? PromptQueue()
        let status = workspace.store.status(of: pane)
        let ready = status == .ready || status == .done
        let problem = queue.add(text, claudeReady: ready)
        queues[pane] = queue
        onChange?()
        return problem
    }

    /// A message from the Agents page. Goes out now when Claude is ready.
    func say(_ text: String, to pane: PaneID) -> QueueText.Problem? {
        var queue = queues[pane] ?? PromptQueue()
        let result = queue.say(text, situation: workspace.promptSituation(of: pane), now: Date())
        guard result.problem == nil else { return result.problem }
        queues[pane] = queue
        apply(result.decision, pane: pane)
        return nil
    }

    func edit(_ id: UUID, text: String, pane: PaneID) -> QueueText.Problem? {
        let problem = queues[pane]?.edit(id, text: text)
        onChange?()
        return problem
    }

    func remove(_ id: UUID, pane: PaneID) {
        queues[pane]?.remove(id)
        if queues[pane]?.items.isEmpty == true { queues[pane] = nil }
        onChange?()
    }

    func move(_ id: UUID, by offset: Int, pane: PaneID) {
        queues[pane]?.move(id, by: offset)
        onChange?()
    }

    func pause(_ pane: PaneID) {
        queues[pane]?.pauseByUser()
        onChange?()
    }

    func resume(_ pane: PaneID) {
        let status = workspace.store.status(of: pane)
        queues[pane]?.resume(now: Date(), readyToSend: status == .ready || status == .done)
        schedule(pane)
        onChange?()
    }

    func sendNow(_ pane: PaneID) {
        guard var queue = queues[pane] else { return }
        let decision = queue.sendNow(situation: workspace.promptSituation(of: pane), now: Date())
        queues[pane] = queue
        apply(decision, pane: pane)
    }

    func sendAgain(_ pane: PaneID) {
        guard var queue = queues[pane] else { return }
        let decision = queue.sendAgain(situation: workspace.promptSituation(of: pane), now: Date())
        queues[pane] = queue
        apply(decision, pane: pane)
    }

    func handle(pane: PaneID, event: HookEvent) {
        if event.isMainAgent {
            if let previous = sessions[pane], previous != event.sessionID {
                queues[pane]?.sessionTakenOver()
            }
            sessions[pane] = event.sessionID
        }
        var queue = queues[pane] ?? PromptQueue()
        let before = queue
        queue.apply(event, now: Date())
        queues[pane] = queue.items.isEmpty && queue.state == nil ? nil : queue
        if queue.state == .waiting, case .stop(false) = event.kind, !queue.items.isEmpty {
            schedule(pane)
        }
        if before.state != queue.state, let reason = queue.pauseReason {
            onPaused?(pane, reason)
        }
        if case .stop(false) = event.kind, queue.items.isEmpty {
            onReadyToAlert?(pane)
        }
        onChange?()
    }

    func paneClosed(_ pane: PaneID) {
        timers[pane]?.invalidate()
        timers[pane] = nil
        queues[pane] = nil
        sessions[pane] = nil
        onChange?()
    }

    /// True when a Done alert should wait, because the queue may still send.
    func holdsDoneAlert(for pane: PaneID) -> Bool {
        QueueAlert.holdsDoneAlert(queue(of: pane))
    }

    private func schedule(_ pane: PaneID) {
        timers[pane]?.invalidate()
        timers[pane] = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick(pane) }
        }
    }

    private func tick(_ pane: PaneID) {
        guard var queue = queues[pane] else {
            timers[pane]?.invalidate()
            timers[pane] = nil
            return
        }
        let before = queue
        let decision = queue.advance(now: Date(), situation: workspace.promptSituation(of: pane))
        queues[pane] = queue
        apply(decision, pane: pane)
        if before.state != queue.state, let reason = queue.pauseReason {
            onPaused?(pane, reason)
        }
        if queue.state != .waiting && queue.state != .sending {
            timers[pane]?.invalidate()
            timers[pane] = nil
            if queue.items.isEmpty || queue.isPaused {
                onReadyToAlert?(pane)
            }
        }
        onChange?()
    }

    private func apply(_ decision: PromptQueue.Decision, pane: PaneID) {
        guard case .send(let text) = decision else {
            onChange?()
            return
        }
        if workspace.trySendPrompt(text, to: pane) {
            schedule(pane)
            Log.queue.info("sent pane=\(pane, privacy: .public)")
        } else {
            queues[pane]?.sendFailed()
            Log.queue.info("send blocked pane=\(pane, privacy: .public)")
            if let reason = queues[pane]?.pauseReason {
                onPaused?(pane, reason)
            }
        }
        onChange?()
    }
}
