import AgentCore
import AppKit

/// Feeds the health rule and passes its notes on.
extension DashboardController {
    func woke() {
        let now = Date()
        for pane in health.keys {
            health[pane]?.woke(at: now)
        }
        reload()
    }

    func lookAtClock() {
        checkHealth(now: Date())
        workspace.continueAfterLimits()
    }

    func applyHealth(_ rule: inout HealthRule, event: HookEvent, at now: Date) {
        rule.event(at: now)
        switch event.kind {
        case .userPromptSubmit:
            rule.turnStarted(at: now)
        case .preToolUse(let name):
            rule.toolStarted(
                id: event.tool.useID, tool: name ?? event.tool.name ?? "", command: event.tool.command,
                background: event.tool.isBackground, at: now
            )
        case .postToolUse:
            rule.toolEnded(id: event.tool.useID, tool: event.tool.name ?? "", at: now)
        case .postToolUseFailure:
            rule.toolFailed(id: event.tool.useID, tool: event.tool.name ?? "", error: event.tool.error ?? "", at: now)
        case .interrupt:
            rule.interrupted(at: now)
        case .stopFailure:
            rule.failed(kind: event.failureKind, at: now)
        default:
            break
        }
    }

    func checkHealth(now: Date, looking: Bool? = nil) {
        workspace.dropFailedStarts()
        let looking = looking ?? NSApplication.shared.isActive
        for pane in health.keys {
            let status = workspace.store.status(of: pane)
            // Time spent waiting for you is not the command's time.
            if status.isWaitingOrAsking { health[pane]?.woke(at: now) }
            if let note = health[pane]?.notification(status: status, now: now, looking: looking) {
                onHealthNote?(pane, note.text)
            }
        }
    }
}
