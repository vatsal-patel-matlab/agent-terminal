import Foundation

/// A short pause after an answer, so a second click cannot allow the next request unseen.
public struct AllowLock: Equatable, Sendable {
    public static let seconds: TimeInterval = 0.6
    private var until = Date.distantPast

    public init() {}

    public mutating func lock(at time: Date) {
        until = time.addingTimeInterval(Self.seconds)
    }

    public func isLocked(at time: Date) -> Bool {
        time < until
    }
}
