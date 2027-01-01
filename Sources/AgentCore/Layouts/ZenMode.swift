/// Zen mode is one agent in full screen. Going in and out of full screen is slow, and the user can also do it
/// without us, so this keeps what the user wants and says when the window must switch.
public struct ZenMode: Equatable, Sendable {
    public private(set) var isOn = false
    /// Full screen without zen mode, which is what leaving it goes back to.
    private var userWantsFullScreen = false
    /// We asked, and macOS has not finished.
    private var hasAsked = false
    private var isMoving = false

    public init() {}

    /// True when the window must switch full screen now. The caller then does it at once.
    public mutating func toggle(isFullScreen: Bool) -> Bool {
        if !isOn, !isMoving, !hasAsked { userWantsFullScreen = isFullScreen }
        isOn.toggle()
        return mustSwitch(isFullScreen: isFullScreen)
    }

    public mutating func willMove(toFullScreen: Bool) {
        isMoving = true
        guard !hasAsked else { return }
        userWantsFullScreen = toFullScreen
        if !toFullScreen { isOn = false }
    }

    /// True when the user changed their mind during the animation, so the window must switch again.
    public mutating func didMove(toFullScreen: Bool) -> Bool {
        isMoving = false
        hasAsked = false
        return mustSwitch(isFullScreen: toFullScreen)
    }

    /// macOS refused. Trying again could go on for ever.
    public mutating func moveFailed(isFullScreen: Bool) {
        self = ZenMode()
        userWantsFullScreen = isFullScreen
    }

    private mutating func mustSwitch(isFullScreen: Bool) -> Bool {
        guard !isMoving, !hasAsked, isFullScreen != (isOn || userWantsFullScreen) else { return false }
        hasAsked = true
        return true
    }
}
