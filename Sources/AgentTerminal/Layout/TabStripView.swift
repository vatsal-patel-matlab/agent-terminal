import AgentCore
import AppKit

struct TabItem: Equatable {
    let paneID: PaneID
    let title: String
    let isFocused: Bool
    /// Shown on screen, but another pane beside it has the keyboard.
    let isVisible: Bool
    let status: AgentStatus
    let queueCount: Int
    let queuePaused: Bool
}

enum TabDragLocation: Equatable {
    /// Over the tab bar, at a gap between tabs (0 is before the first).
    case gap(Int)
    /// Somewhere else, in window coordinates.
    case outside(NSPoint)
}

@MainActor
protocol TabStripViewDelegate: AnyObject {
    func tabStripView(_ view: TabStripView, didSelect paneID: PaneID)
    func tabStripView(_ view: TabStripView, didRequestClose paneID: PaneID)
    func tabStripView(_ view: TabStripView, didRename paneID: PaneID, title: String)
    func tabStripView(_ view: TabStripView, didDrag paneID: PaneID, over location: TabDragLocation)
    func tabStripView(_ view: TabStripView, didDrop paneID: PaneID, at location: TabDragLocation)
    func tabStripViewDidRequestNewTab(_ view: TabStripView)
    func tabStripViewDidRequestSplitRight(_ view: TabStripView)
    func tabStripViewDidRequestSplitDown(_ view: TabStripView)
    func tabStripViewDidRequestSearch(_ view: TabStripView)
    func tabStripViewDidRequestBrowser(_ view: TabStripView)
    func tabStripViewDidRequestAgents(_ view: TabStripView)
    func tabStripView(_ view: TabStripView, didRequestGoal paneID: PaneID)
}

/// Tabs on the left with "+" right after the last one, split buttons on the right.
/// Tabs shown side by side share an outline.
@MainActor
final class TabStripView: NSView, Themed {
    static var height: CGFloat { Density.current.tabStripHeight }

    private enum Metrics {
        static let margin: CGFloat = 10
        /// Room for the red, yellow and green window buttons.
        static let windowButtons: CGFloat = 84
        static let gap: CGFloat = 4
        @MainActor static var itemHeight: CGFloat { Density.current.tabHeight }
        static let minTabWidth: CGFloat = 110
        static let maxTabWidth: CGFloat = 160
        /// In a narrower window the tabs need the room more.
        static let widthForSearchText: CGFloat = 1000
    }

    weak var delegate: TabStripViewDelegate?
    private let scrollView = NSScrollView()
    private let tabContainer = NSView()
    private let gapMarker = NSView()
    private var tabButtons: [TabButton] = []
    private var groupOutlines: [(view: NSView, tabs: Range<Int>)] = []
    private var tabWidth = Metrics.maxTabWidth
    private var focusedPane: PaneID?
    private var agentsSelected = false
    private let agentsButton = NSButton(title: AppAction.agents.title, target: nil, action: nil)
    private let agentsSeparator = NSView()
    let updateButton = UpdateButton()

    private lazy var newTabButton = StripIconButton(symbol: "plus", label: AppAction.newTab.title) { [weak self] in
        guard let self else { return }
        delegate?.tabStripViewDidRequestNewTab(self)
    }

    private lazy var splitRightButton = StripIconButton(symbol: "rectangle.split.2x1", label: AppAction.splitRight.title) { [weak self] in
        guard let self else { return }
        delegate?.tabStripViewDidRequestSplitRight(self)
    }

    private lazy var splitDownButton = StripIconButton(symbol: "rectangle.split.1x2", label: AppAction.splitDown.title) { [weak self] in
        guard let self else { return }
        delegate?.tabStripViewDidRequestSplitDown(self)
    }

    let searchButton = SearchButton()

    private lazy var browserButton = StripIconButton(symbol: "globe", label: "Browser") { [weak self] in
        guard let self else { return }
        delegate?.tabStripViewDidRequestBrowser(self)
    }

    var showsBrowser = false {
        didSet {
            browserButton.isHidden = !showsBrowser
            needsLayout = true
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        scrollView.drawsBackground = false
        // Inside the title bar, macOS would push the tabs down and clicks would miss them.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none
        scrollView.documentView = tabContainer
        gapMarker.wantsLayer = true
        gapMarker.isHidden = true
        agentsButton.bezelStyle = .inline
        agentsButton.isBordered = false
        agentsButton.font = .systemFont(ofSize: 12, weight: .medium)
        agentsButton.wantsLayer = true
        agentsButton.layer?.cornerRadius = Theme.controlRadius
        agentsButton.target = self
        agentsButton.action = #selector(agentsClicked)
        agentsSeparator.wantsLayer = true
        searchButton.onPress = { [weak self] in
            guard let self else { return }
            delegate?.tabStripViewDidRequestSearch(self)
        }
        [scrollView, newTabButton, searchButton, browserButton, splitRightButton, splitDownButton, gapMarker, agentsButton, agentsSeparator, updateButton]
            .forEach(addSubview)
        applyTheme()
    }

    func applyTheme() {
        gapMarker.layer?.backgroundColor = Theme.accentText.cgColor
        agentsSeparator.layer?.backgroundColor = Theme.hairline.cgColor
        groupOutlines.forEach { Self.paint($0.view) }
        showAgentsSelected()
    }

    private static func paint(_ outline: NSView) {
        outline.layer?.borderColor = Theme.hairline.cgColor
        outline.layer?.backgroundColor = Theme.hover.cgColor
    }

    private func showAgentsSelected() {
        agentsButton.contentTintColor = agentsSelected ? Theme.text : Theme.mutedText
        agentsButton.layer?.backgroundColor = (agentsSelected ? Theme.selectedTab : NSColor.clear).cgColor
    }

    func showShortcuts(_ shortcuts: ShortcutRules) {
        agentsButton.title = shortcuts.buttonTitle(AppAction.agents.title, for: .agents)
        agentsButton.setAccessibilityLabel(shortcuts.hint(AppAction.agents.title, for: .agents))
        newTabButton.label = shortcuts.hint(AppAction.newTab.title, for: .newTab)
        splitRightButton.label = shortcuts.hint(AppAction.splitRight.title, for: .splitRight)
        splitDownButton.label = shortcuts.hint(AppAction.splitDown.title, for: .splitDown)
        browserButton.label = shortcuts.hint(AppAction.browser.title, for: .browser)
        searchButton.showShortcuts(shortcuts)
        needsLayout = true
    }

    @objc private func agentsClicked() {
        delegate?.tabStripViewDidRequestAgents(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    /// Reuses the tab views, so a title change cannot interrupt a click or a drag.
    func reload(groups: [[TabItem]], agentsSelected: Bool = false) {
        self.agentsSelected = agentsSelected
        showAgentsSelected()
        let items = groups.flatMap { $0 }
        while tabButtons.count > items.count {
            tabButtons.removeLast().removeFromSuperview()
        }
        while tabButtons.count < items.count {
            let button = TabButton()
            button.delegate = self
            tabContainer.addSubview(button)
            tabButtons.append(button)
        }
        for (button, item) in zip(tabButtons, items) {
            var shown = item
            if agentsSelected {
                shown = TabItem(
                    paneID: item.paneID, title: item.title, isFocused: false, isVisible: false,
                    status: item.status, queueCount: item.queueCount, queuePaused: item.queuePaused
                )
            }
            button.update(shown)
        }
        reloadOutlines(groupSizes: groups.map(\.count))

        layoutTabs()
        let focused = items.firstIndex(where: \.isFocused)
        if let focused, items[focused].paneID != focusedPane {
            focusedPane = items[focused].paneID
            tabContainer.scrollToVisible(tabButtons[focused].frame)
        }
    }

    func beginRename(_ paneID: PaneID) {
        guard let button = tabButtons.first(where: { $0.paneID == paneID }) else { return }
        tabContainer.scrollToVisible(button.frame)
        button.beginRename()
    }

    private func reloadOutlines(groupSizes: [Int]) {
        groupOutlines.forEach { $0.view.removeFromSuperview() }
        groupOutlines = []
        var start = 0
        for size in groupSizes {
            defer { start += size }
            guard size > 1 else { continue }
            let outline = NSView()
            outline.wantsLayer = true
            outline.layer?.cornerRadius = Theme.controlRadius
            outline.layer?.borderWidth = 1
            Self.paint(outline)
            tabContainer.addSubview(outline, positioned: .below, relativeTo: tabButtons.first)
            groupOutlines.append((outline, start ..< start + size))
        }
    }

    override var mouseDownCanMoveWindow: Bool { false }

    /// The empty part of the tab bar works like a title bar.
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.performZoom(nil)
        } else {
            window?.performDrag(with: event)
        }
    }

    override func layout() {
        super.layout()
        layoutTabs()
        centerWindowButtons()
    }

    /// macOS puts the window buttons back whenever it lays out the title bar.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window, let titleBar = window.standardWindowButton(.closeButton)?.superview else { return }
        titleBar.postsFrameChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowChanged), name: NSView.frameDidChangeNotification, object: titleBar)
        for name in [NSWindow.didUpdateNotification, NSWindow.didResizeNotification] {
            center.addObserver(self, selector: #selector(windowChanged), name: name, object: window)
        }
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            center.addObserver(self, selector: #selector(fullScreenChanged), name: name, object: window)
        }
    }

    @objc private func windowChanged(_ notification: Notification) {
        centerWindowButtons()
    }

    @objc private func fullScreenChanged(_ notification: Notification) {
        needsLayout = true
    }

    private var isFullScreen: Bool {
        window?.styleMask.contains(.fullScreen) ?? false
    }

    /// macOS places these for a shorter title bar, so line them up with the tabs.
    private func centerWindowButtons() {
        guard !isFullScreen, let window,
              let titleBar = window.standardWindowButton(.closeButton)?.superview?.superview,
              let frameView = titleBar.superview
        else { return }
        let titleBarFrame = NSRect(
            x: 0, y: frameView.bounds.height - Self.height, width: frameView.bounds.width, height: Self.height
        )
        if titleBar.frame != titleBarFrame { titleBar.frame = titleBarFrame }
        for (index, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
            guard let button = window.standardWindowButton(kind) else { continue }
            let origin = NSPoint(x: 16 + CGFloat(index) * 20, y: (Self.height - button.frame.height) / 2)
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
        }
    }

    private func layoutTabs() {
        let size = Metrics.itemHeight
        let y = (bounds.height - size) / 2
        let updateWidth = updateButton.width(height: size)
        updateButton.frame = NSRect(x: bounds.width - Metrics.margin - updateWidth, y: y, width: updateWidth, height: size)
        splitDownButton.frame = NSRect(x: updateButton.frame.minX - Metrics.gap - size, y: y, width: size, height: size)
        splitRightButton.frame = splitDownButton.frame.offsetBy(dx: -(size + Metrics.gap), dy: 0)
        browserButton.frame = splitRightButton.frame.offsetBy(dx: -(size + Metrics.gap), dy: 0)

        let searchRight = (showsBrowser ? browserButton : splitRightButton).frame.minX - Metrics.gap
        searchButton.isWide = bounds.width >= Metrics.widthForSearchText
        searchButton.frame = NSRect(x: searchRight - searchButton.width, y: y, width: searchButton.width, height: size)

        let newTabSpace = size + Metrics.gap * 3
        let leading = isFullScreen ? Metrics.margin : Metrics.windowButtons
        let agentsWidth = max(92, agentsButton.intrinsicContentSize.width + Metrics.gap * 2)
        agentsButton.frame = NSRect(x: leading, y: y, width: agentsWidth, height: size)
        agentsSeparator.frame = NSRect(x: agentsButton.frame.maxX + 6, y: y + (size - 16) / 2, width: 1, height: 16)
        let tabsLeading = agentsSeparator.frame.maxX + 6
        let available = max(0, searchButton.frame.minX - tabsLeading - newTabSpace)
        let count = CGFloat(max(tabButtons.count, 1))
        tabWidth = min(Metrics.maxTabWidth, max(Metrics.minTabWidth, (available / count).rounded(.down)))
        let contentWidth = tabWidth * CGFloat(tabButtons.count)

        scrollView.frame = NSRect(x: tabsLeading, y: y, width: min(contentWidth, available), height: size)
        tabContainer.frame = NSRect(x: 0, y: 0, width: contentWidth, height: size)
        for (index, button) in tabButtons.enumerated() {
            button.frame = NSRect(x: CGFloat(index) * tabWidth, y: 0, width: tabWidth - Metrics.gap, height: size)
        }
        for outline in groupOutlines {
            outline.view.frame = NSRect(
                x: CGFloat(outline.tabs.lowerBound) * tabWidth, y: 0,
                width: CGFloat(outline.tabs.count) * tabWidth - Metrics.gap, height: size
            )
        }
        newTabButton.frame = NSRect(x: scrollView.frame.maxX + Metrics.gap, y: y, width: size, height: size)
    }

    private func dragLocation(at windowPoint: NSPoint) -> TabDragLocation {
        guard bounds.contains(convert(windowPoint, from: nil)) else { return .outside(windowPoint) }
        let x = tabContainer.convert(windowPoint, from: nil).x
        return .gap(min(max(Int((x / tabWidth).rounded()), 0), tabButtons.count))
    }

    private func showGapMarker(_ location: TabDragLocation?) {
        guard case .gap(let gap)? = location else {
            gapMarker.isHidden = true
            return
        }
        let x = convert(NSPoint(x: CGFloat(gap) * tabWidth - Metrics.gap / 2, y: 0), from: tabContainer).x
        gapMarker.frame = NSRect(x: x - 1, y: scrollView.frame.minY, width: 2, height: Metrics.itemHeight)
        gapMarker.isHidden = false
    }
}

extension TabStripView: TabButtonDelegate {
    func tabButton(_ button: TabButton, didSelect paneID: PaneID) {
        delegate?.tabStripView(self, didSelect: paneID)
    }

    func tabButton(_ button: TabButton, didRequestClose paneID: PaneID) {
        delegate?.tabStripView(self, didRequestClose: paneID)
    }

    func tabButton(_ button: TabButton, didRename paneID: PaneID, title: String) {
        delegate?.tabStripView(self, didRename: paneID, title: title)
    }

    func tabButton(_ button: TabButton, didDrag paneID: PaneID, to windowPoint: NSPoint) {
        let location = dragLocation(at: windowPoint)
        showGapMarker(location)
        delegate?.tabStripView(self, didDrag: paneID, over: location)
    }

    func tabButton(_ button: TabButton, didDrop paneID: PaneID, at windowPoint: NSPoint) {
        showGapMarker(nil)
        delegate?.tabStripView(self, didDrop: paneID, at: dragLocation(at: windowPoint))
    }

    func tabButton(_ button: TabButton, didRequestGoal paneID: PaneID) {
        delegate?.tabStripView(self, didRequestGoal: paneID)
    }
}
