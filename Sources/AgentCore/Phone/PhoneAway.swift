import Foundation

/// Whether you use the phone and not the Mac. Then requests wait for the phone.
public enum PhoneAway {
    public static let idleSeconds: TimeInterval = 60
    public static let phoneSeconds: TimeInterval = 600

    public static func isAway(
        lastPhoneAt: Date?, isLocked: Bool, idleSeconds: TimeInterval, now: Date
    ) -> Bool {
        guard let lastPhoneAt, now.timeIntervalSince(lastPhoneAt) < phoneSeconds else { return false }
        return isLocked || idleSeconds >= Self.idleSeconds
    }
}
