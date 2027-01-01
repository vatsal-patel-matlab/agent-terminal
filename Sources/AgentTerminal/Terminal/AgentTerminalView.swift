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
    weak var miniMap: MiniMapView?
    private var look: TerminalLook?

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
        ignoreProgressReports()
        hideScrollerIfUnused()
        acceptDrops()
    }

    /// With a visible size, SwiftTerm's font setter also resets the terminal. Then a running program loses
    /// its hidden cursor and its arrow keys. So the font changes at size zero, and going back to the real
    /// size gives the shell its new rows and columns, just like a resized window.
    private func setFont(_ font: NSFont, lineSpacing: Double) {
        let size = frame.size
        setFrameSize(.zero)
        self.font = font
        self.lineSpacing = lineSpacing
        setFrameSize(size)
        hideScrollerIfUnused()
    }

    /// Keeps the text and the running program. Only what changed is set, because a program may have chosen its
    /// own cursor, and a new font clears the selection.
    func apply(_ new: TerminalLook) {
        let old = look
        look = new
        if old?.font != new.font || old?.lineSpacing != new.lineSpacing { setFont(new.font, lineSpacing: new.lineSpacing) }
        if old?.palette != new.palette || old?.isSeeThrough != new.isSeeThrough { setColors(new) }
        if old?.cursorStyle != new.cursorStyle { getTerminal().setCursorStyle(new.cursorStyle) }
    }

    private func setColors(_ look: TerminalLook) {
        let palette = look.palette
        // See-through, the pane behind paints the colour. Programs can still ask which colour it is.
        nativeBackgroundColor = Theme.color(palette.terminal).withAlphaComponent(look.isSeeThrough ? 0 : 1)
        nativeForegroundColor = Theme.color(palette.text)
        caretColor = Theme.color(palette.cursor)
        caretTextColor = Theme.color(palette.terminal)
        selectedTextBackgroundColor = Theme.color(palette.selection)
        selectedTextForegroundColor = Theme.color(palette.text)
        // Last, because SwiftTerm makes the other 240 colours from these and the two above.
        installColors(palette.ansi.map { color in
            let hex = color.value
            return Color(red8: UInt16(hex >> 16 & 0xFF), green8: UInt16(hex >> 8 & 0xFF), blue8: UInt16(hex & 0xFF))
        })
    }

    /// SwiftTerm draws a blue line for these (OSC 9;4). The status icon already shows that Claude works.
    private func ignoreProgressReports() {
        getTerminal().registerOscHandler(code: 9) { _ in }
    }

    override func dataReceived(slice: ArraySlice<UInt8>) {
        super.dataReceived(slice: slice)
        hideScrollerIfUnused()
        miniMap?.contentChanged()
    }

    override func scrolled(source: TerminalView, position: Double) {
        miniMap?.needsLayout = true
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