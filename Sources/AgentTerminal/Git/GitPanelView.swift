import AppKit

enum GitPanelPage {
    case worktrees
    case review
}

/// Right-side panel in the main window. Width is kept by the parent.
@MainActor
final class GitPanelView: NSView {
    var onClose: (() -> Void)?
    var onFillWindow: (() -> Void)?
    var onSelectPage: ((GitPanelPage) -> Void)?
    var onResize: ((CGFloat) -> Void)?

    let worktrees = WorktreeListView()
    private let review: ReviewPanelView
    private let resizeEdge = PanelResizeEdge()

    private let worktreesTab = NSButton(title: "Worktrees", target: nil, action: nil)
    private let reviewTab = NSButton(title: "Review", target: nil, action: nil)
    private lazy var fillButton = StripIconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Fill window") { [weak self] in
        self?.onFillWindow?()
    }
    private lazy var closeButton = StripIconButton(symbol: "xmark", label: "Close") { [weak self] in
        self?.onClose?()
    }
    private let hairline = NSView()
    private(set) var page: GitPanelPage = .worktrees

    init(review: ReviewPanelView) {
        self.review = review
        super.init(frame: .zero)
        resizeEdge.onDrag = { [weak self] x in
            guard let self else { return }
            onResize?(convert(bounds, to: nil).maxX - x)
        }
        wantsLayer = true
        layer?.backgroundColor = Theme.window.cgColor
        [worktreesTab, reviewTab].forEach {
            $0.bezelStyle = .inline
            $0.isBordered = false
            $0.font = .systemFont(ofSize: 11, weight: .medium)
        }
        worktreesTab.target = self
        worktreesTab.action = #selector(showWorktrees)
        worktreesTab.setAccessibilityLabel("Worktrees")
        reviewTab.target = self
        reviewTab.action = #selector(showReview)
        reviewTab.setAccessibilityLabel("Review")
        hairline.wantsLayer = true
        hairline.layer?.backgroundColor = Theme.hairline.cgColor
        [worktreesTab, reviewTab, fillButton, closeButton, hairline, worktrees, review, resizeEdge].forEach(addSubview)
        show(page: .worktrees)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Git panel")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(page: GitPanelPage) {
        self.page = page
        worktrees.isHidden = page != .worktrees
        review.isHidden = page != .review
        worktreesTab.contentTintColor = page == .worktrees ? Theme.text : Theme.mutedText
        reviewTab.contentTintColor = page == .review ? Theme.text : Theme.mutedText
        worktreesTab.setAccessibilityValue(page == .worktrees ? "selected" : "")
        reviewTab.setAccessibilityValue(page == .review ? "selected" : "")
        needsLayout = true
    }

    func setFillsWindow(_ fills: Bool) {
        resizeEdge.isHidden = fills
        fillButton.toolTip = fills ? "Restore panel" : "Fill window"
        fillButton.setAccessibilityLabel(fills ? "Restore panel" : "Fill window")
    }

    override func layout() {
        super.layout()
        let button: CGFloat = 22
        closeButton.frame = NSRect(x: bounds.width - button - 8, y: bounds.height - 30, width: button, height: button)
        fillButton.frame = NSRect(x: closeButton.frame.minX - button - 4, y: bounds.height - 30, width: button, height: button)
        worktreesTab.frame = NSRect(x: 10, y: bounds.height - 30, width: 78, height: 20)
        reviewTab.frame = NSRect(x: 90, y: bounds.height - 30, width: 58, height: 20)
        hairline.frame = NSRect(x: 0, y: bounds.height - 36, width: bounds.width, height: 1)
        let body = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - 36))
        worktrees.frame = body
        review.frame = body
        resizeEdge.frame = NSRect(x: 0, y: 0, width: PanelResizeEdge.width, height: bounds.height)
        layer?.borderWidth = 1
        layer?.borderColor = Theme.hairline.cgColor
    }

    @objc private func showWorktrees() {
        onSelectPage?(.worktrees)
    }

    @objc private func showReview() {
        onSelectPage?(.review)
    }
}


/// The left edge of the panel. Drag it to make the panel wider.
@MainActor
private final class PanelResizeEdge: NSView {
    static let width: CGFloat = 6
    var onDrag: ((CGFloat) -> Void)?

    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) { onDrag?(event.locationInWindow.x) }
}
