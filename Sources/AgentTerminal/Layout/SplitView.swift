import AgentCore
import AppKit

@MainActor
protocol SplitViewDelegate: AnyObject {
    func splitViewDidResize(_ splitView: SplitView, paneID: PaneID, ratio: Double)
}

@MainActor
final class SplitView: NSSplitView {
    let axis: SplitAxis
    let ratio: Double
    let firstPaneAfterDivider: PaneID
    weak var ratioDelegate: SplitViewDelegate?

    init(axis: SplitAxis, ratio: Double, firstPaneAfterDivider: PaneID) {
        self.axis = axis
        self.ratio = ratio
        self.firstPaneAfterDivider = firstPaneAfterDivider
        super.init(frame: .zero)
        isVertical = axis == .vertical
        delegate = self
    }

    override var dividerThickness: CGFloat { Theme.paneGap }

    /// The gap between panes is the divider.
    override func drawDivider(in rect: NSRect) {}

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func setPositionFromRatio() {
        guard arrangedSubviews.count == 2 else { return }
        let total = isVertical ? bounds.width : bounds.height
        guard total > 0 else { return }
        setPosition(total * ratio, ofDividerAt: 0)
    }

    private var appliedInitialSplitPosition = false

    override func layout() {
        super.layout()
        guard arrangedSubviews.count == 2, !appliedInitialSplitPosition else { return }
        let total = isVertical ? bounds.width : bounds.height
        guard total > 1 else { return }
        appliedInitialSplitPosition = true
        setPositionFromRatio()
    }
}

extension SplitView: NSSplitViewDelegate {
    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard arrangedSubviews.count == 2, appliedInitialSplitPosition, window != nil else { return }
        let firstSubview = arrangedSubviews[0]
        let leading = isVertical ? firstSubview.frame.width : firstSubview.frame.height
        let total = isVertical ? bounds.width : bounds.height
        guard total > 0 else { return }
        ratioDelegate?.splitViewDidResize(self, paneID: firstPaneAfterDivider, ratio: leading / total)
    }

    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        false
    }
}
