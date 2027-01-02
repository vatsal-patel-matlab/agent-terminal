import AgentCore
import AppKit
import Testing
@testable import AgentTerminal

/// A window with one terminal that has the keyboard.
@MainActor
final class TypingPractice {
    let workspace: WorkspaceController
    let session: TerminalPaneSession
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500), styleMask: .titled, backing: .buffered, defer: false)

    init() throws {
        let home = try PracticeHome()
        workspace = WorkspaceController(
            store: AgentStore(), socketPath: nil, accounts: home.accounts, browserSettings: home.browserSettings
        )
        session = TerminalPaneSession(paneID: PaneID(), startDirectory: NSTemporaryDirectory(), socketPath: nil)
        window.isReleasedWhenClosed = false
        workspace.window = window
        workspace.sessions[session.paneID] = session
        workspace.store.add(pane: session.paneID)
        session.terminalView.frame = NSRect(x: 0, y: 0, width: 800, height: 500)
        window.contentView?.addSubview(session.terminalView)
        session.focus()
    }

    /// True when the app took the key, so the terminal view never sees it.
    func press(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags) throws -> Bool {
        workspace.handleKeyDown(try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        )))
    }
}

@Suite(.serialized) @MainActor
struct LineKeyPageTests {
    private static let arrow: NSEvent.ModifierFlags = [.function, .numericPad]

    @Test func theTerminalGetsTheLineKeys() throws {
        let practice = try TypingPractice()
        #expect(try practice.press(51, "\u{7F}", .command))
        #expect(try practice.press(123, "\u{F702}", Self.arrow.union(.command)))
        #expect(try practice.press(124, "\u{F703}", Self.arrow.union(.option)))
        // Other lines of a prompt may still be there, so a queued prompt must wait.
        #expect(practice.workspace.store.hasUnsentText(in: practice.session.paneID))
        #expect(try !practice.press(51, "\u{7F}", []))
    }

    @Test func otherFieldsKeepTheirKeys() throws {
        let practice = try TypingPractice()
        practice.window.makeFirstResponder(nil)
        #expect(try !practice.press(51, "\u{7F}", .command))
        #expect(try !practice.press(123, "\u{F702}", Self.arrow.union(.command)))
    }
}
