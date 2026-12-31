import AgentCore
import AppKit
import SwiftTerm

final class AgentTerminalView: LocalProcessTerminalView {
    var onMouseDown: (() -> Void)?
    var onPaste: (() -> Void)?

    override init(frame: NSRect) {
        var options = TerminalOptions.default
        options.scrollback = 10_000
        options.termName = ShellEnvironment.term
        super.init(frame: frame, options: options)
        do {
            try setUseMetal(false)
        } catch {
            Log.terminal.error("metal renderer disabled: \(String(describing: error), privacy: .public)")
        }
        font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        lineSpacing = 1.15
        nativeBackgroundColor = Theme.terminal
        nativeForegroundColor = Theme.text
        caretColor = Theme.accentText
        selectedTextBackgroundColor = Theme.selection
        installColors(Theme.ansi.map { hex in
            Color(red8: UInt16(hex >> 16 & 0xFF), green8: UInt16(hex >> 8 & 0xFF), blue8: UInt16(hex & 0xFF))
        })
        getTerminal().setCursorStyle(.steadyBlock)
        ignoreProgressReports()
        hideScrollerIfUnused()
        acceptDrops()
    }

    /// SwiftTerm draws a blue line for these (OSC 9;4). The status icon already shows that Claude works.
    private func ignoreProgressReports() {
        getTerminal().registerOscHandler(code: 9) { _ in }
    }

    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        hideScrollerIfUnused()
    }

    /// SwiftTerm draws an empty scroll bar even when there is nothing to scroll.
    private func hideScrollerIfUnused() {
        subviews.first { $0 is NSScroller }?.isHidden = !canScroll
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        super.mouseDown(with: event)
    }

    override func paste(_ sender: Any) {
        onPaste?()
        super.paste(sender)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }
}