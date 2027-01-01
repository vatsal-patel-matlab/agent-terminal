import CoreGraphics
import Foundation

/// Tells whether someone is using this Mac: is it locked, and when was the last key or mouse move.
@MainActor
final class ScreenLock: NSObject {
    private(set) var isLocked = false

    override init() {
        super.init()
        observe("com.apple.screenIsLocked", #selector(locked))
        observe("com.apple.screenIsUnlocked", #selector(unlocked))
    }

    /// Only real keys and mice count, not events that programs make.
    var idleSeconds: TimeInterval {
        // All bits set is Apple's "any input event". Swift has no name for it.
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
    }

    private func observe(_ name: String, _ action: Selector) {
        // Without "deliver immediately", macOS keeps these back while the app is not in front.
        DistributedNotificationCenter.default().addObserver(
            self, selector: action, name: Notification.Name(name), object: nil, suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func locked() { isLocked = true }

    @objc private func unlocked() { isLocked = false }
}
