import AgentCore
import AppKit
import SwiftTerm

final class AgentTerminalView: LocalProcessTerminalView {
    var onMouseDown: (() -> Void)?
    var onPaste: (() -> Void)?
    /// What a ⌘-click may have meant, and whether it was underlined as a link.
    var onOpenFile: (([PathInText], Bool) -> Void)?
    var clickedPaths: [PathInText] = []
    private(set) var mouseDownPoint: NSPoint?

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
        font = Self.font(ofSize: TextSizeRule.normal)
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

    private static func font(ofSize points: Int) -> NSFont {
        .monospacedSystemFont(ofSize: CGFloat(points), weight: .regular)
    }

    /// With a visible size, SwiftTerm's font setter also resets the terminal. Then a running program loses
    /// its hidden cursor and its arrow keys. So the font changes at size zero, and going back to the real
    /// size gives the shell its new rows and columns, just like a resized window.
    func setTextSize(_ points: Int) {
        let newFont = Self.font(ofSize: points)
        guard newFont.pointSize != font.pointSize else { return }
        let size = frame.size
        setFrameSize(.zero)
        font = newFont
        setFrameSize(size)
        hideScrollerIfUnused()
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
        mouseDownPoint = event.locationInWindow
        onMouseDown?()
        super.mouseDown(with: event)
    }

    /// SwiftTerm would open any file with its default app, and that runs scripts.
    override func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        if !openIfFile(link) { super.requestOpenLink(source: source, link: link, params: params) }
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