import Testing
@testable import AgentCore

/// `#expect` cannot call a function that changes a struct.
private final class Practice {
    private var zen = ZenMode()
    var isOn: Bool { zen.isOn }
    func toggle(isFullScreen: Bool) -> Bool { zen.toggle(isFullScreen: isFullScreen) }
    func willMove(toFullScreen: Bool) { zen.willMove(toFullScreen: toFullScreen) }
    func didMove(toFullScreen: Bool) -> Bool { zen.didMove(toFullScreen: toFullScreen) }
    func moveFailed(isFullScreen: Bool) { zen.moveFailed(isFullScreen: isFullScreen) }
}

@Test func zenGoesInAndOutOfFullScreen() {
    let zen = Practice()
    #expect(zen.toggle(isFullScreen: false))
    #expect(zen.isOn)
    zen.willMove(toFullScreen: true)
    #expect(!zen.didMove(toFullScreen: true))
    #expect(zen.isOn)
    #expect(zen.toggle(isFullScreen: true))
    #expect(!zen.isOn)
    zen.willMove(toFullScreen: false)
    #expect(!zen.didMove(toFullScreen: false))
}

@Test func zenStaysInFullScreenWhenTheWindowWasThere() {
    let zen = Practice()
    zen.willMove(toFullScreen: true)
    #expect(!zen.didMove(toFullScreen: true))
    #expect(!zen.toggle(isFullScreen: true))
    #expect(zen.isOn)
    #expect(!zen.toggle(isFullScreen: true))
    #expect(!zen.isOn)
}

@Test func macOSWayOutEndsZen() {
    let zen = Practice()
    _ = zen.toggle(isFullScreen: false)
    zen.willMove(toFullScreen: true)
    _ = zen.didMove(toFullScreen: true)
    zen.willMove(toFullScreen: false)
    #expect(!zen.isOn)
    #expect(!zen.didMove(toFullScreen: false))
}

@Test func quickPressesWaitForTheAnimation() {
    let zen = Practice()
    #expect(zen.toggle(isFullScreen: false))
    // Before macOS even said that it starts.
    #expect(!zen.toggle(isFullScreen: false))
    zen.willMove(toFullScreen: true)
    #expect(!zen.toggle(isFullScreen: false))
    #expect(!zen.toggle(isFullScreen: false))
    #expect(!zen.isOn)
    // It went in, but the last press was off.
    #expect(zen.didMove(toFullScreen: true))
    zen.willMove(toFullScreen: false)
    // On again while it goes out.
    #expect(!zen.toggle(isFullScreen: true))
    #expect(zen.isOn)
    #expect(zen.didMove(toFullScreen: false))
    zen.willMove(toFullScreen: true)
    #expect(!zen.didMove(toFullScreen: true))
    // Our own way in was never the user's wish for full screen.
    #expect(zen.toggle(isFullScreen: true))
}

@Test func zenDuringTheUsersOwnMoveKeepsTheirFullScreen() {
    let zen = Practice()
    zen.willMove(toFullScreen: true)
    #expect(!zen.toggle(isFullScreen: false))
    #expect(!zen.didMove(toFullScreen: true))
    #expect(zen.isOn)
    #expect(!zen.toggle(isFullScreen: true))
}

@Test func refusedFullScreenIsNotTriedAgain() {
    let zen = Practice()
    _ = zen.toggle(isFullScreen: false)
    zen.willMove(toFullScreen: true)
    zen.moveFailed(isFullScreen: false)
    #expect(!zen.isOn)
    #expect(zen.toggle(isFullScreen: false))
}
