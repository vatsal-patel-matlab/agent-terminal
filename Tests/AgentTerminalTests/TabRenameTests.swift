import AgentCore
import AppKit
import Testing
@testable import AgentTerminal

@MainActor
private final class RenameRecorder: TabButtonDelegate {
    var renamed: [(PaneID, String)] = []

    func tabButton(_ button: TabButton, didRename paneID: PaneID, title: String) { renamed.append((paneID, title)) }
    func tabButton(_ button: TabButton, didSelect paneID: PaneID) {}
    func tabButton(_ button: TabButton, didRequestClose paneID: PaneID) {}
    func tabButton(_ button: TabButton, didDrag paneID: PaneID, to windowPoint: NSPoint) {}
    func tabButton(_ button: TabButton, didDrop paneID: PaneID, at windowPoint: NSPoint) {}
    func tabButton(_ button: TabButton, didRequestGoal paneID: PaneID) {}
}

/// Takes the keyboard, as a terminal does.
private final class KeyboardView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

@MainActor
private final class Tab {
    let window = MainWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: .titled, backing: .buffered, defer: true)
    let terminal = KeyboardView()
    let button = TabButton()
    let recorder = RenameRecorder()
    let pane = PaneID()

    init() {
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(terminal)
        window.contentView?.addSubview(button)
        button.frame = NSRect(x: 0, y: 0, width: 160, height: 28)
        button.delegate = recorder
        show("Old", pane: pane)
        window.makeFirstResponder(terminal)
        button.beginRename()
    }

    func show(_ title: String, pane: PaneID, status: AgentStatus = .noAgent) {
        button.update(TabItem(
            paneID: pane, title: title, isFocused: true, isVisible: true,
            status: status, queueCount: 0, queuePaused: false
        ))
    }

    func type(_ text: String) throws {
        let editor = try #require(button.renameField?.currentEditor() as? NSTextView)
        editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
    }

    func press(_ selector: Selector) throws {
        let editor = try #require(button.renameField?.currentEditor() as? NSTextView)
        editor.doCommand(by: selector)
    }
}

@MainActor
@Test func returnKeepsTheNewTabNameAndGivesTheKeyboardBack() throws {
    let tab = Tab()
    try tab.type("  New  ")
    try tab.press(#selector(NSResponder.insertNewline(_:)))
    #expect(tab.recorder.renamed.map(\.1) == ["New"])
    #expect(tab.recorder.renamed.first?.0 == tab.pane)
    #expect(tab.button.renameField == nil)
    #expect(tab.window.firstResponder === tab.terminal)
}

@MainActor
@Test func escapeCancelsARename() throws {
    let tab = Tab()
    try tab.type("New")
    try tab.press(#selector(NSResponder.cancelOperation(_:)))
    #expect(tab.recorder.renamed.isEmpty)
    #expect(tab.window.firstResponder === tab.terminal)
}

@MainActor
@Test func anEmptyOrUnchangedNameRenamesNothing() throws {
    for text in ["   ", "Old"] {
        let tab = Tab()
        try tab.type(text)
        try tab.press(#selector(NSResponder.insertNewline(_:)))
        #expect(tab.recorder.renamed.isEmpty)
    }
}

@MainActor
@Test func typingSurvivesARedrawOfTheSamePane() throws {
    let tab = Tab()
    try tab.type("New")
    tab.show("Terminal title", pane: tab.pane, status: .working)
    #expect(tab.button.renameField?.stringValue == "New")
    tab.window.makeFirstResponder(tab.terminal)
    #expect(tab.recorder.renamed.map(\.1) == ["New"])
}

@MainActor
@Test func aTabReusedForAnotherPaneOrRemovedRenamesNothing() throws {
    let reused = Tab()
    try reused.type("New")
    reused.show("Other", pane: PaneID())
    #expect(reused.button.renameField == nil)
    #expect(reused.recorder.renamed.isEmpty)
    #expect(reused.window.firstResponder === reused.terminal)

    let closed = Tab()
    try closed.type("New")
    closed.button.removeFromSuperview()
    #expect(closed.recorder.renamed.isEmpty)
}
