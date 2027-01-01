import AgentCore
import Foundation

/// How full each agent's context is, and the limits of each account.
extension WorkspaceController {
    func handleStatusReport(paneIDText: String, body: Data) {
        guard let pane = PaneID(uuidString: paneIDText), sessions[pane] != nil,
              let report = UsageReport.parse(body, now: Date())
        else { return Log.hooks.debug("status ignored reason=closed pane or bad report") }
        guard report.sessionID == store.sessionID(of: pane) else {
            return Log.hooks.debug("status ignored pane=\(pane, privacy: .public) reason=other session")
        }
        let account = report.accountFolder.map(accountID)
        usage.take(report, from: pane, account: account ?? "")
        // The Agents page looks every second by itself.
        paneLayout.chrome(of: pane)?.refreshGit()
    }

    func accountID(ofFolder folder: String) -> String {
        ClaudeAccount.inFolder(folder, home: homeDirectory).id
    }

    func context(of pane: PaneID) -> ContextUsage? {
        usage.context(of: pane, session: store.sessionID(of: pane))
    }

    /// For the Agents page, in the order of the accounts.
    func accountLimits() -> [AccountLimitsRow] {
        let limits = usage.limits(at: Date())
        let known = accounts.all.map(\.id)
        let others = limits.keys.filter { !known.contains($0) }.sorted()
        return (known + others).compactMap { id in
            limits[id].map { AccountLimitsRow(id: id, name: accountName(id), limits: $0) }
        }
    }

    private func accountName(_ id: String) -> String {
        if id.isEmpty { return "Unknown account" }
        return accounts.all.first { $0.id == id }?.name ?? ClaudeAccount.inFolder(id, home: homeDirectory).name
    }
}
