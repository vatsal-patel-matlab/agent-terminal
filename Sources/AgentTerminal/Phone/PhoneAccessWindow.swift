import AppKit
import SwiftUI

@MainActor
final class PhoneAccessWindow: NSObject, NSWindowDelegate {
    private let access: PhoneAccess
    private let sessions: PhoneSessions
    private var window: NSWindow?

    init(access: PhoneAccess, sessions: PhoneSessions) {
        self.access = access
        self.sessions = sessions
        super.init()
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Nobody can compare the numbers any more, so nothing may stay half paired.
    func windowWillClose(_ notification: Notification) {
        if case .finishing = access.pairingStep { return }
        access.cancelPairing()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 680),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = "Phone Access"
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Theme.raised
        window.delegate = self
        window.minSize = NSSize(width: 480, height: 420)
        window.contentView = NSHostingView(rootView: PhoneAccessView(access: access, sessions: sessions))
        window.center()
        return window
    }
}
