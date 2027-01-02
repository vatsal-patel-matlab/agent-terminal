import Foundation

/// How long something has taken or waited, in one short unit. Every list shows it the same way.
public enum ElapsedText {
    public static func short(_ interval: TimeInterval) -> String {
        guard interval.isFinite, interval > 0 else { return "0s" }
        let seconds = Int(min(interval, TimeInterval(Int32.max)))
        if seconds < 60 { return "\(seconds)s" }
        return seconds < 3600 ? "\(seconds / 60)m" : "\(seconds / 3600)h"
    }
}
