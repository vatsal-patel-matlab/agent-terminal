import AgentCore
import AppKit
import SwiftTerm
import Testing
@testable import AgentTerminal

/// A terminal without a shell, in a window that is never shown.
@MainActor
private final class Practice {
    let terminal = AgentTerminalView(frame: .zero)
    let box: TerminalBox
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [], backing: .buffered, defer: true)

    init() {
        box = TerminalBox(terminalView: terminal)
        window.isReleasedWhenClosed = false
        window.contentView = box
        box.layoutSubtreeIfNeeded()
    }

    var miniMap: MiniMapView? { box.subviews.compactMap { $0 as? MiniMapView }.first }

    func show(_ shows: Bool) {
        box.showsMiniMap = shows
        box.layoutSubtreeIfNeeded()
    }

    var text: String {
        let terminal = terminal.getTerminal()
        return terminal.allRows.compactMap { row -> String? in
            guard let line = terminal.getScrollInvariantLine(row: row) else { return nil }
            return (line.isWrapped ? "" : "\n") + line.translateToString(trimRight: true)
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
@Suite struct MiniMapTests {
    @Test func showingAndHidingKeepsTheWholeText() {
        let practice = Practice()
        let wide = String(repeating: "abcdefghij", count: 30)
        practice.terminal.feed(text: (0 ..< 400).map { "\($0) \(wide)" }.joined(separator: "\r\n") + "\r\n")
        let before = practice.text
        let width = practice.terminal.frame.width
        practice.show(true)
        #expect(practice.terminal.frame.width == width - MiniMapView.width)
        #expect(practice.miniMap?.frame.maxX == 900)
        #expect(practice.text == before)
        practice.show(false)
        #expect(practice.miniMap == nil)
        #expect(practice.terminal.frame.width == width)
        #expect(practice.text == before)
    }

    @Test func everyRowIsCountedAlsoWhenOldOnesWereDropped() {
        let practice = Practice()
        let terminal = practice.terminal.getTerminal()
        #expect(terminal.allRows == 0 ..< terminal.rows)
        practice.terminal.feed(text: String(repeating: "x\r\n", count: 10_500))
        #expect(terminal.allRows.count == 10_000 + terminal.rows)
        #expect(terminal.allRows.lowerBound > 0)
    }

    @Test func aNarrowOrEmptyPaneHasNoStrip() {
        let practice = Practice()
        practice.show(true)
        practice.window.setContentSize(NSSize(width: 300, height: 400))
        practice.box.layoutSubtreeIfNeeded()
        #expect(practice.miniMap?.frame.width == 0)
        #expect(practice.terminal.frame.width == 300)
        practice.box.frame = .zero
        practice.box.layoutSubtreeIfNeeded()
        #expect(practice.terminal.frame.width == 300)
    }

    @Test func theStripMovesWithItsTerminal() {
        let practice = Practice()
        practice.show(true)
        let other = ViewBox()
        practice.window.setContentSize(NSSize(width: 700, height: 300))
        practice.window.contentView = other
        other.take(practice.box)
        other.layoutSubtreeIfNeeded()
        #expect(practice.miniMap?.frame == NSRect(x: 640, y: 0, width: 60, height: 300))
        #expect(practice.terminal.frame.width == 640)
    }

    @Test func aFullScreenProgramHidesTheStripButNotItsRoom() {
        let practice = Practice()
        practice.show(true)
        practice.terminal.feed(text: "\u{1B}[?1049h")
        practice.miniMap?.viewDidMoveToWindow()
        #expect(practice.miniMap?.isHidden == true)
        #expect(practice.terminal.frame.width == 840)
        practice.terminal.feed(text: "\u{1B}[?1049l")
        practice.miniMap?.viewDidMoveToWindow()
        #expect(practice.miniMap?.isHidden == false)
    }

    @Test func aClickScrollsThere() throws {
        let practice = Practice()
        practice.show(true)
        practice.terminal.feed(text: String(repeating: "x\r\n", count: 5000))
        let terminal = practice.terminal.getTerminal()
        let end = terminal.getTopVisibleRow()
        #expect(end > 4000)
        func press(_ type: NSEvent.EventType, y: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 870, y: y), modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }
        practice.miniMap?.mouseDown(with: try press(.leftMouseDown, y: 499))
        #expect(terminal.getTopVisibleRow() == 0)
        practice.miniMap?.mouseDragged(with: try press(.leftMouseDragged, y: 250))
        #expect(abs(terminal.getTopVisibleRow() - end / 2) < 60)
        practice.miniMap?.mouseDragged(with: try press(.leftMouseDragged, y: -50))
        #expect(terminal.getTopVisibleRow() == end)
    }
}
