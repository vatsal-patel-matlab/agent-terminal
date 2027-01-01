import AppKit
import SwiftUI
import Testing
@testable import AgentTerminal

/// The way that macOS 13 gives keys to the lists. It runs on every version, so it can be tested here.
@MainActor
private final class KeyPage {
    let window = MainWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: .titled, backing: .buffered, defer: true)
    let list = ListKeyView()
    var pressed: [String] = []
    var usesKeys = true

    init() {
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(list)
        list.keys = [.return, .delete, .c]
        list.isFocused = true
        list.action = { [unowned self] key, withCommand in
            pressed.append(withCommand ? "cmd \(key)" : "\(key)")
            return usesKeys
        }
    }

    func press(_ characters: String, _ flags: NSEvent.ModifierFlags = [], isRepeat: Bool = false) throws {
        window.sendEvent(try keyDown(characters, flags, isRepeat: isRepeat))
    }
}

private func keyDown(_ characters: String, _ flags: NSEvent.ModifierFlags = [], isRepeat: Bool = false) throws -> NSEvent {
    try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: characters, isARepeat: isRepeat, keyCode: 0
    ))
}

/// Remembers the keys that the lists left alone.
private final class PlainView: NSView {
    var got = 0
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { got += 1 }
}

/// A table without rows refuses the keyboard.
private final class FocusableTable: NSTableView {
    override var acceptsFirstResponder: Bool { true }
}

@MainActor
@Test func keysHaveTheSameNameInBothFrameworks() throws {
    let names: [(KeyEquivalent, ListKey)] = [(.return, .return), (.space, .space), (.delete, .delete), (.escape, .escape)]
    for (key, expected) in names { #expect(ListKey(rawValue: key.character) == expected) }
    let typed: [(String, ListKey?)] = [
        ("\r", .return), (" ", .space), ("\u{7F}", .delete), ("\u{1B}", .escape), ("c", .c), ("o", .o), ("p", .p), ("x", nil), ("", nil),
    ]
    for (characters, expected) in typed { #expect(ListKey(try keyDown(characters)) == expected) }
}

@MainActor
@Test func theFocusedListGetsItsKeysAndNoOthers() throws {
    let page = KeyPage(), plain = PlainView()
    page.window.contentView?.addSubview(plain)
    #expect(page.window.makeFirstResponder(plain))
    try page.press("\r")
    try page.press("\u{7F}", .command)
    #expect(page.pressed == ["return", "cmd delete"] && plain.got == 0)
    try page.press("x")
    try page.press("o")
    try page.press("c", isRepeat: true)
    #expect(page.pressed.count == 2 && plain.got == 3, "Other keys and held keys go on")
    page.usesKeys = false
    try page.press("c")
    #expect(page.pressed.last == "c" && plain.got == 4, "A key without a use goes on")
}

@MainActor
@Test func aListWithoutTheKeyboardTakesNothing() throws {
    let page = KeyPage(), plain = PlainView()
    page.window.contentView?.addSubview(plain)
    page.window.makeFirstResponder(plain)
    page.list.isFocused = false
    try page.press("c")
    page.list.isFocused = true
    page.list.isHidden = true
    try page.press("c")
    page.list.isHidden = false
    page.list.removeFromSuperview()
    try page.press("c")
    #expect(page.pressed.isEmpty && plain.got == 3)
}

@MainActor
@Test func typingNeverReachesAListThatStillCountsAsFocused() throws {
    let page = KeyPage()
    let typing: [NSView] = [AgentTerminalView(frame: .zero), SubmitTextView(frame: .zero), FocusableTable(frame: .zero)]
    for view in typing {
        page.window.contentView?.addSubview(view)
        page.window.makeFirstResponder(view)
        #expect(page.window.firstResponder === view)
        try page.press("c")
        try page.press("\r")
    }
    page.window.makeFirstResponder(nil)
    try page.press("c")
    #expect(page.pressed.isEmpty, "Also not when no view has the keyboard")
}
