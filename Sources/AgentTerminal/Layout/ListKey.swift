import AppKit
import SwiftUI

/// The keys that the lists use besides the arrows.
enum ListKey: Character {
    case `return` = "\r"
    case space = " "
    case delete = "\u{8}"
    case escape = "\u{1B}"
    case c = "c"
    case o = "o"
    case p = "p"

    /// AppKit has another character than SwiftUI for the same delete key.
    private static let appKitDelete: Character = "\u{7F}"

    /// Only for key events. AppKit raises an error for any other kind.
    init?(_ event: NSEvent) {
        guard let character = event.charactersIgnoringModifiers?.first else { return nil }
        self.init(rawValue: character == Self.appKitDelete ? Self.delete.rawValue : character)
    }
}

/// Gets the key and whether Command is down. False means that the list has no use for it.
typealias ListKeyAction = (_ key: ListKey, _ withCommand: Bool) -> Bool

extension View {
    /// macOS 13 has no `onKeyPress`, so there `MainWindow` brings the keys.
    @ViewBuilder
    func onListKeys(_ keys: Set<ListKey>, isFocused: Bool, action: @escaping ListKeyAction) -> some View {
        if #available(macOS 14, *) {
            onKeyPress(keys: Set(keys.map { KeyEquivalent($0.rawValue) }), phases: .down) { press in
                guard let key = ListKey(rawValue: press.key.character) else { return .ignored }
                return action(key, press.modifiers.contains(.command)) ? .handled : .ignored
            }
        } else {
            background(ListKeyReceiver(keys: keys, isFocused: isFocused, action: action))
        }
    }
}

struct ListKeyReceiver: NSViewRepresentable {
    let keys: Set<ListKey>
    let isFocused: Bool
    let action: ListKeyAction

    func makeNSView(context: Context) -> ListKeyView { ListKeyView() }

    func updateNSView(_ view: ListKeyView, context: Context) {
        view.keys = keys
        view.isFocused = isFocused
        view.action = action
    }
}

/// Stands behind a list and takes its keys from the window.
@MainActor
final class ListKeyView: NSView {
    var keys: Set<ListKey> = []
    var isFocused = false
    var action: ListKeyAction?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        (window as? MainWindow)?.addListKeys(self)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func handle(_ event: NSEvent) -> Bool {
        guard isFocused, !event.isARepeat, !isHiddenOrHasHiddenAncestor, listHasKeyboard,
              let key = ListKey(event), keys.contains(key)
        else { return false }
        return action?(key, event.modifierFlags.contains(.command)) ?? false
    }

    /// SwiftUI can still call a list focused after the keyboard went to a terminal, a text field or a table.
    private var listHasKeyboard: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return !(responder is NSTextInputClient) && !(responder is NSControl)
    }
}
