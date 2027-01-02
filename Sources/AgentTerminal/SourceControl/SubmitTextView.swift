import AppKit
import SwiftUI

/// Plain text of several lines. Return makes a new line, Cmd+Return sends, Tab leaves.
@MainActor
final class SubmitTextView: NSTextView, Themed {
    static let escapeKey: UInt16 = 53
    private static let returnKey: UInt16 = 36
    var onEscape: (() -> Void)?
    var onSubmit: (() -> Void)?

    static func isSubmit(_ event: NSEvent) -> Bool {
        event.keyCode == returnKey && event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
    }

    func setUp(in scroll: NSScrollView) {
        isRichText = false
        allowsUndo = true
        font = .systemFont(ofSize: 13)
        applyTheme()
        drawsBackground = false
        isVerticallyResizable = true
        autoresizingMask = .width
        textContainer?.widthTracksTextView = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        scroll.documentView = self
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
    }

    func applyTheme() {
        textColor = Theme.text
        insertionPointColor = Theme.accentText
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    // AppKit asks an input method first, so a Tab for marked text never gets here.
    override func insertTab(_ sender: Any?) {
        leave { $0.nextValidKeyView }
    }

    override func insertBacktab(_ sender: Any?) {
        leave { $0.previousValidKeyView }
    }

    /// Option+Tab.
    override func insertTabIgnoringFieldEditor(_ sender: Any?) {
        insertText("\t", replacementRange: selectedRange())
    }

    /// With no control to go to, or only a terminal, the keyboard stays here.
    private func leave(_ neighbour: (NSView) -> NSView?) {
        // These boxes appear after their window did, so its Tab order may not know them yet.
        window?.recalculateKeyViewLoop()
        guard let next = neighbour(self), !(next is AgentTerminalView) else { return }
        window?.makeFirstResponder(next)
    }

    override func keyDown(with event: NSEvent) {
        if Self.isSubmit(event) {
            onSubmit?()
            return
        }
        super.keyDown(with: event)
    }
}

/// The same text field for SwiftUI.
struct SubmitTextField: NSViewRepresentable {
    @Binding var text: String
    let label: String
    let focusRequests: Int
    let onSubmit: () -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, focusRequests: focusRequests) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(), view = SubmitTextView()
        view.setUp(in: scroll)
        view.delegate = context.coordinator
        view.textContainerInset = NSSize(width: 3, height: 6)
        view.setAccessibilityLabel(label)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? SubmitTextView else { return }
        context.coordinator.text = $text
        if context.coordinator.focusRequests != focusRequests {
            context.coordinator.focusRequests = focusRequests
            view.window?.makeFirstResponder(view)
        }
        view.onSubmit = onSubmit
        view.onEscape = onEscape
        // While an input method composes a letter, the text must be left alone.
        if view.string != text, !view.hasMarkedText() { view.string = text }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        var focusRequests: Int

        init(text: Binding<String>, focusRequests: Int) {
            self.text = text
            self.focusRequests = focusRequests
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }
}
