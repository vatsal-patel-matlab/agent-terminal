import AgentCore
import AppKit
import SwiftUI

enum GitPanelPage {
    case worktrees
    case review
    /// Only when the user turned it on.
    case browser
}

/// Right-side panel in the main window. Width is kept by the parent.
@MainActor
final class GitPanelView: NSView, Themed {
    var onClose: (() -> Void)?
    var onFillWindow: (() -> Void)?
    var onSelectPage: ((GitPanelPage) -> Void)?
    var onResize: ((CGFloat) -> Void)?

    let worktrees = WorktreeListView()
    private let review: ReviewPanelView
    let browserBox = ViewBox()
    var showsBrowser = false { didSet { tabs.rootView = pageTabs; needsLayout = true } }
    private let resizeEdge = PanelResizeEdge()

    private lazy var tabs = NSHostingView(rootView: pageTabs)
    private lazy var fillButton = StripIconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Fill window") { [weak self] in
        self?.onFillWindow?()
    }
    private lazy var closeButton = StripIconButton(symbol: "xmark", label: "Close") { [weak self] in
        self?.onClose?()
    }
    private let hairline = NSView()
    private var fillsWindow = false
    var shortcuts = ShortcutRules(changed: [:]) { didSet { showFillLabel() } }
    private(set) var page: GitPanelPage = .review
    var worktreeCount = 0 { didSet { if worktreeCount != oldValue { tabs.rootView = pageTabs; needsLayout = true } } }

    init(review: ReviewPanelView) {
        self.review = review
        super.init(frame: .zero)
        resizeEdge.onDrag = { [weak self] x in
            guard let self else { return }
            onResize?(convert(bounds, to: nil).maxX - x)
        }
        wantsLayer = true
        layer?.cornerRadius = Theme.paneRadius
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        hairline.wantsLayer = true
        [tabs, fillButton, closeButton, hairline, worktrees, review, browserBox, resizeEdge].forEach(addSubview)
        show(page: page)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Changes, worktrees and browser")
        applyTheme()
    }

    func applyTheme() {
        layer?.backgroundColor = Theme.surface(Theme.window).cgColor
        layer?.borderColor = Theme.hairline.cgColor
        hairline.layer?.backgroundColor = Theme.hairline.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(page: GitPanelPage) {
        self.page = page
        worktrees.isHidden = page != .worktrees
        review.isHidden = page != .review
        browserBox.isHidden = page != .browser
        tabs.rootView = pageTabs
        needsLayout = true
    }

    /// The Agents page shows the same review. The one on screen has it.
    func takeReview() {
        guard review.superview !== self else { return }
        addSubview(review, positioned: .below, relativeTo: resizeEdge)
        show(page: page)
    }

    private var pageTabs: PageTabs<GitPanelPage> {
        PageTabs(
            items: [
                .init(id: .review, title: "Changes"),
                // One is only the project folder itself.
                .init(id: .worktrees, title: "Worktrees", count: worktreeCount > 1 ? worktreeCount : 0),
            ] + (showsBrowser ? [.init(id: .browser, title: "Browser")] : []),
            selected: page, select: { [weak self] in self?.onSelectPage?($0) }
        )
    }

    func setFillsWindow(_ fills: Bool) {
        resizeEdge.isHidden = fills
        fillsWindow = fills
        showFillLabel()
    }

    private func showFillLabel() {
        fillButton.label = shortcuts.hint(fillsWindow ? "Restore panel" : "Fill window", for: .fillChanges)
    }

    override func layout() {
        super.layout()
        let button: CGFloat = 24, header: CGFloat = 38, buttonY = bounds.height - 31
        closeButton.frame = NSRect(x: bounds.width - button - 8, y: buttonY, width: button, height: button)
        fillButton.frame = NSRect(x: closeButton.frame.minX - button - 4, y: buttonY, width: button, height: button)
        tabs.frame = NSRect(x: 12, y: bounds.height - 32, width: tabs.fittingSize.width, height: 26)
        hairline.frame = NSRect(x: 0, y: bounds.height - header, width: bounds.width, height: 1)
        let body = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - header))
        worktrees.frame = body
        browserBox.frame = body
        if review.superview === self { review.frame = body }
        resizeEdge.frame = NSRect(x: 0, y: 0, width: PanelResizeEdge.width, height: bounds.height)
    }
}

/// The edge of a panel. Drag it to make the panel wider.
@MainActor
final class PanelResizeEdge: NSView {
    static let width: CGFloat = 6
    var onDrag: ((CGFloat) -> Void)?
    var onDragEnd: (() -> Void)?

    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) { onDrag?(event.locationInWindow.x) }
    override func mouseUp(with event: NSEvent) { onDragEnd?() }
}
