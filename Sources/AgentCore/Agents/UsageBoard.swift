import Foundation

/// The last numbers of every pane and every account. Context belongs to a pane, limits to an account.
public struct UsageBoard: Equatable, Sendable {
    private var reports: [PaneID: UsageReport] = [:]
    /// The key is the folder of the account. Empty when Claude did not tell it.
    private var limits: [String: AccountLimits] = [:]

    public init() {}

    public mutating func take(_ report: UsageReport, from pane: PaneID, account: String) {
        let last = reports.updateValue(report, forKey: pane)?.limits
        var known = limits[account] ?? AccountLimits()
        known.fiveHour = Self.newer(report.limits.fiveHour, last: last?.fiveHour) ?? known.fiveHour
        known.sevenDay = Self.newer(report.limits.sevenDay, last: last?.sevenDay) ?? known.sevenDay
        limits[account] = known
    }

    /// A quiet agent repeats old numbers, which must not replace newer ones of another agent.
    private static func newer(_ limit: LimitUsage?, last: LimitUsage?) -> LimitUsage? {
        limit == last ? nil : limit
    }

    public mutating func remove(pane: PaneID) {
        reports[pane] = nil
    }

    /// Nil as soon as another session, or none, runs in the pane.
    public func context(of pane: PaneID, session: String?) -> ContextUsage? {
        guard let report = reports[pane], report.sessionID == session else { return nil }
        return report.context
    }

    /// Accounts with a limit that still counts.
    public func limits(at now: Date) -> [String: AccountLimits] {
        limits.mapValues { $0.current(at: now) }.filter { !$0.value.isEmpty }
    }
}
