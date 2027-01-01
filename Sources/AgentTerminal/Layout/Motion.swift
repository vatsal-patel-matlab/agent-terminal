import AppKit

/// The one place that decides whether anything may move.
@MainActor
enum Motion {
    static let duration: TimeInterval = 0.18

    /// Follows the settings.
    static var isWanted = true

    static var isAllowed: Bool {
        isWanted && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
