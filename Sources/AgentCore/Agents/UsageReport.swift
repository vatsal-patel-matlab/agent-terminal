import Foundation

/// How full the context of one agent is.
public struct ContextUsage: Equatable, Sendable {
    static let warnPercent = 80

    public let percent: Int
    public var isNearlyFull: Bool { percent >= Self.warnPercent }
    public var text: String { "\(percent)% context" }
    public var spoken: String { isNearlyFull ? "\(text), nearly full" : text }
}

/// How much of one limit is used, and when it starts again.
public struct LimitUsage: Equatable, Sendable {
    static let warnPercent = 90

    public let percent: Int
    public let resetsAt: Date
    public var isNearlyFull: Bool { percent >= Self.warnPercent }

    /// Only the time today, otherwise also the day.
    public func resetText(now: Date, calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).hour().minute()
        let isToday = calendar.isDate(resetsAt, inSameDayAs: now)
        return "resets \(resetsAt.formatted(isToday ? style : style.weekday(.abbreviated)))"
    }
}

public struct AccountLimits: Equatable, Sendable {
    public var fiveHour: LimitUsage?
    public var sevenDay: LimitUsage?

    public var isEmpty: Bool { fiveHour == nil && sevenDay == nil }

    /// A limit that started again says nothing about now.
    func current(at now: Date) -> AccountLimits {
        AccountLimits(
            fiveHour: fiveHour.flatMap { $0.resetsAt > now ? $0 : nil },
            sevenDay: sevenDay.flatMap { $0.resetsAt > now ? $0 : nil }
        )
    }
}

/// The few numbers we take from what Claude tells its status line. The rest is dropped here.
public struct UsageReport: Equatable, Sendable {
    public let sessionID: String
    public let context: ContextUsage?
    public let limits: AccountLimits
    /// The Claude folder of the account, read from where the conversation is saved.
    public let accountFolder: String?

    /// More than full is possible for a moment. Far more is a mistake.
    private static let believablePercent = 0.0...1000.0
    private static let longestWait: TimeInterval = 30 * 24 * 60 * 60

    public static func parse(_ data: Data, now: Date) -> UsageReport? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sessionID = object["session_id"] as? String, !sessionID.isEmpty
        else { return nil }
        let window = object["context_window"] as? [String: Any]
        let limits = object["rate_limits"] as? [String: Any]
        return UsageReport(
            sessionID: sessionID,
            context: percent(window?["used_percentage"]).map(ContextUsage.init(percent:)),
            limits: AccountLimits(
                fiveHour: limit(limits?["five_hour"], now: now), sevenDay: limit(limits?["seven_day"], now: now)
            ),
            accountFolder: accountFolder(transcript: object["transcript_path"] as? String)
        )
    }

    private static func limit(_ value: Any?, now: Date) -> LimitUsage? {
        guard let fields = value as? [String: Any], let percent = percent(fields["used_percentage"]),
              let seconds = number(fields["resets_at"])
        else { return nil }
        let wait = seconds - now.timeIntervalSince1970
        guard wait > 0, wait < longestWait else { return nil }
        return LimitUsage(percent: percent, resetsAt: Date(timeIntervalSince1970: seconds))
    }

    private static func percent(_ value: Any?) -> Int? {
        guard let number = number(value), believablePercent.contains(number) else { return nil }
        return min(100, Int(number))
    }

    /// `true` is a number for Foundation, but not for us.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }

    /// Conversations are in `ACCOUNT/projects/PROJECT/SESSION.jsonl`.
    private static func accountFolder(transcript: String?) -> String? {
        guard let transcript, transcript.hasPrefix("/") else { return nil }
        let projects = URL(fileURLWithPath: transcript).deletingLastPathComponent().deletingLastPathComponent()
        return projects.lastPathComponent == "projects" ? projects.deletingLastPathComponent().path : nil
    }
}
