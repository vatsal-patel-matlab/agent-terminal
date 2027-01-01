import AgentCore
import AppKit
import SwiftTerm

/// All rows of a terminal in small, with the visible part marked. Click or drag to go there.
@MainActor
final class MiniMapView: NSView, Themed {
    static let width: CGFloat = 60
    private static let margin: CGFloat = 5
    /// Fast output would otherwise redraw this many times a second.
    private static let redrawDelay: TimeInterval = 0.3

    private weak var terminalView: AgentTerminalView?
    private let mark = ClickThroughView()
    private var redrawTimer: Timer?
    private var grab: Double = 0

    init(terminalView: AgentTerminalView) {
        self.terminalView = terminalView
        super.init(frame: .zero)
        wantsLayer = true
        mark.wantsLayer = true
        mark.layer?.cornerRadius = 2
        mark.layer?.borderWidth = 1
        addSubview(mark)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Mini-map of the output")
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    deinit { redrawTimer?.invalidate() }

    func applyTheme() {
        mark.layer?.backgroundColor = Theme.ink.withAlphaComponent(0.1).cgColor
        mark.layer?.borderColor = Theme.ink.withAlphaComponent(0.18).cgColor
        needsDisplay = true
    }

    /// Called for every piece of output, so it only starts a timer.
    func contentChanged() {
        guard redrawTimer == nil, window != nil else { return }
        redrawTimer = Timer.scheduledTimer(withTimeInterval: Self.redrawDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func refresh() {
        redrawTimer?.invalidate()
        redrawTimer = nil
        // A full-screen program has nothing to scroll. Its size stays, so nothing wraps again when it starts and ends.
        isHidden = terminalView?.getTerminal().isCurrentBufferAlternate ?? true
        needsDisplay = true
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { refresh() }
    }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
        needsLayout = true
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    override func layout() {
        super.layout()
        guard let scale, let top = terminalView?.getTerminal().getTopVisibleRow() else { return }
        let place = scale.mark(top: top)
        mark.frame = NSRect(x: 1, y: place.y, width: max(0, bounds.width - 2), height: place.height)
    }

    // MARK: Going somewhere

    override func mouseDown(with event: NSEvent) {
        guard let scale, let terminal = terminalView?.getTerminal() else { return }
        grab = scale.grab(at: convert(event.locationInWindow, from: nil).y, top: terminal.getTopVisibleRow())
        mouseDragged(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let scale else { return }
        terminalView?.scrollTo(row: scale.top(at: convert(event.locationInWindow, from: nil).y, grab: grab))
    }

    /// Always scrolls the output, also when the program in the terminal wants the mouse for itself.
    override func scrollWheel(with event: NSEvent) {
        guard let terminalView else { return }
        let reports = terminalView.allowMouseReporting
        terminalView.allowMouseReporting = false
        terminalView.scrollWheel(with: event)
        terminalView.allowMouseReporting = reports
    }

    // MARK: Drawing

    private var scale: MiniMapScale? {
        guard let terminal = terminalView?.getTerminal() else { return nil }
        return MiniMapScale(rows: terminal.allRows.count, visibleRows: terminal.rows, height: bounds.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let scale, let terminal = terminalView?.getTerminal(), let context = NSGraphicsContext.current?.cgContext else { return }
        let first = terminal.allRows.lowerBound
        var blocks: [MiniMapInk: [CGRect]] = [:]
        for sample in scale.samples {
            guard let line = terminal.getScrollInvariantLine(row: first + sample.row) else { continue }
            for run in MiniMapScale.runs(inks(of: line)) {
                blocks[run.ink, default: []].append(CGRect(
                    x: Self.margin + CGFloat(run.start), y: sample.y, width: CGFloat(run.count), height: 1
                ))
            }
        }
        for (ink, rects) in blocks {
            context.setFillColor(ink.color.withAlphaComponent(0.7).cgColor)
            context.fill(rects)
        }
    }

    /// One cell for each point of the strip. A wide terminal has more cells, and the ones between are left out.
    private func inks(of line: BufferLine) -> [MiniMapInk?] {
        let points = min(line.count, max(0, Int(bounds.width - Self.margin * 2)))
        return (0 ..< points).map { MiniMapInk(line[$0 * line.count / points]) }
    }
}

/// The colour of one cell: of its text, or of its background where there is no text.
private enum MiniMapInk: Hashable {
    case text
    case ansi(UInt8)
    case rgb(UInt32)

    init?(_ cell: CharData) {
        let character = cell.getCharacter()
        let isEmpty = cell.isSimpleRune && (character == " " || character == "\0")
        switch isEmpty ? cell.attribute.bg : cell.attribute.fg {
        case .ansi256(let code): self = .ansi(code)
        case .trueColor(let red, let green, let blue): self = .rgb(UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue))
        case .defaultColor, .defaultInvertedColor:
            if isEmpty { return nil }
            self = .text
        }
    }

    var color: NSColor {
        switch self {
        case .text: return Theme.text
        case .rgb(let value): return Theme.rgb(value)
        case .ansi(let code): return Theme.rgb(Self.value(of: Int(code)))
        }
    }

    /// After the 16 colours of the theme, every terminal has the same 6 x 6 x 6 colours and 24 greys.
    private static func value(of code: Int) -> UInt32 {
        if Theme.palette.ansi.indices.contains(code) { return Theme.palette.ansi[code].value }
        if code >= 232 { return UInt32(8 + (code - 232) * 10) * 0x010101 }
        let steps: [UInt32] = [0, 95, 135, 175, 215, 255]
        let index = max(0, code - 16)
        return steps[index / 36 % 6] << 16 | steps[index / 6 % 6] << 8 | steps[index % 6]
    }
}

extension Terminal {
    /// SwiftTerm does not tell how many rows it keeps. It numbers them from the first one that is not dropped yet.
    var allRows: Range<Int> {
        let first = buffer.totalLinesTrimmed
        var low = first, high = first + buffer.getCorrectBufferLength(rows)
        while low < high {
            let middle = (low + high) / 2
            if getScrollInvariantLine(row: middle) == nil { high = middle } else { low = middle + 1 }
        }
        return first ..< low
    }
}
