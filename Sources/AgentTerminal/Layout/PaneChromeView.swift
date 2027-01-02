import AgentCore
import AppKit

@MainActor
protocol PaneChromeViewDelegate: AnyObject {
    func paneChromeViewDidClick(_ view: PaneChromeView)
    func paneChromeViewDidRequestClose(_ view: PaneChromeView)
    func paneChromeViewQueue(_ view: PaneChromeView) -> PromptQueue
    func paneChromeViewDidToggleQueue(_ view: PaneChromeView)
    func paneChromeViewDidPauseQueue(_ view: PaneChromeView)
    func paneChromeViewDidResumeQueue(_ view: PaneChromeView)
    func paneChromeViewDidSendNow(_ view: PaneChromeView)
    func paneChromeViewDidSendAgain(_ view: PaneChromeView)
    func paneChromeViewDidRemoveFirst(_ view: PaneChromeView)
    func paneChromeViewDidAddPrompt(_ view: PaneChromeView)
    func paneChromeView(_ view: PaneChromeView, didRemovePrompt id: UUID)
    func paneChromeView(_ view: PaneChromeView, didEditPrompt id: UUID)
    func paneChromeViewQueueExpanded(_ view: PaneChromeView) -> Bool
    func paneChromeViewComposerOpen(_ view: PaneChromeView) -> Bool
    func paneChromeViewComposerText(_ view: PaneChromeView) -> String
    func paneChromeView(_ view: PaneChromeView, composerChanged text: String)
    func paneChromeViewDidCloseComposer(_ view: PaneChromeView)
    func paneChromeView(_ view: PaneChromeView, didMovePrompt id: UUID, by offset: Int)
    func paneChromeViewSelectedPrompt(_ view: PaneChromeView) -> UUID?
    func paneChromeViewGit(_ view: PaneChromeView) -> PaneGitBarState
    func paneChromeViewDidRequestReview(_ view: PaneChromeView)
    func paneChromeViewDidRequestNewTask(_ view: PaneChromeView)
    func paneChromeViewOffersResume(_ view: PaneChromeView) -> Bool
    func paneChromeView(_ view: PaneChromeView, didAnswerResume resume: Bool)
    func paneChromeViewLimitState(_ view: PaneChromeView) -> LimitContinue.State?
    func paneChromeView(_ view: PaneChromeView, didAnswerContinue continues: Bool)
    func paneChromeViewDidRequestAllPanes(_ view: PaneChromeView)
}

struct PaneGitBarState {
    var status: GitStatus?
    var commitsAhead: Int
    var sharedWith: String?
    var inGitFolder: Bool
    var visible: Bool
    var context: ContextUsage?
}

/// The rounded card around one terminal.
/// Side by side, each card has a header, so it is clear which one its close button closes.
@MainActor
final class PaneChromeView: NSView, Themed {
    private static var headerHeight: CGFloat { Density.current.paneHeaderHeight }
    /// Between the terminal and the edge, as chosen in the settings.
    static var inset: CGFloat = 8

    let paneID: PaneID
    let contentView = NSView()
    weak var delegate: PaneChromeViewDelegate?
    private let isSplit: Bool
    private let titleLabel = NSTextField(labelWithString: "")
    private let statusIcon = StatusIconView()
    private let borderView = ClickThroughView()
    private let queueBar = QueueBarView()
    private let queueList = QueueListView()
    private let composer = QueueComposerView()
    private let footer = PaneFooterView()
    private var gitBar: GitBarView { footer.gitBar }
    private var status: AgentStatus = .noAgent
    private var isFocused = false

    private lazy var closeButton = StripIconButton(symbol: "xmark", label: "Close", pointSize: 9) { [weak self] in
        guard let self else { return }
        delegate?.paneChromeViewDidRequestClose(self)
    }

    private lazy var hiddenButton = HiddenPanesButton { [weak self] in
        guard let self else { return }
        delegate?.paneChromeViewDidRequestAllPanes(self)
    }

    /// Panes of this tab that focus mode hides.
    var hiddenCount = 0 {
        didSet {
            guard hiddenCount != oldValue else { return }
            hiddenButton.show(count: hiddenCount)
            needsLayout = true
        }
    }

    init(paneID: PaneID, isSplit: Bool) {
        self.paneID = paneID
        self.isSplit = isSplit
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Theme.paneRadius
        layer?.masksToBounds = true

        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        borderView.wantsLayer = true
        borderView.layer?.cornerRadius = Theme.paneRadius
        addSubview(contentView)
        footer.attach(queueBar: queueBar, queueList: queueList, composer: composer)
        addSubview(footer)
        gitBar.onReview = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidRequestReview(self)
        }
        gitBar.onNewTask = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidRequestNewTask(self)
        }
        footer.resumeBar.onAnswer = { [weak self] resume in
            guard let self else { return }
            delegate?.paneChromeView(self, didAnswerResume: resume)
        }
        footer.continueBar.onAnswer = { [weak self] continues in
            guard let self else { return }
            delegate?.paneChromeView(self, didAnswerContinue: continues)
        }
        queueBar.isHidden = true
        queueList.isHidden = true
        composer.isHidden = true
        composer.onChange = { [weak self] text in
            guard let self else { return }
            delegate?.paneChromeView(self, composerChanged: text)
        }
        composer.onClose = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidCloseComposer(self)
        }
        queueBar.onToggle = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidToggleQueue(self)
        }
        queueBar.onPause = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidPauseQueue(self)
        }
        queueBar.onResume = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidResumeQueue(self)
        }
        queueBar.onSendNow = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidSendNow(self)
        }
        queueBar.onSendAgain = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidSendAgain(self)
        }
        queueBar.onRemoveFirst = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidRemoveFirst(self)
        }
        queueList.onAdd = { [weak self] in
            guard let self else { return }
            delegate?.paneChromeViewDidAddPrompt(self)
        }
        queueList.onRemove = { [weak self] id in
            guard let self else { return }
            delegate?.paneChromeView(self, didRemovePrompt: id)
        }
        queueList.onEdit = { [weak self] id in
            guard let self else { return }
            delegate?.paneChromeView(self, didEditPrompt: id)
        }
        queueList.onMove = { [weak self] id, offset in
            guard let self else { return }
            delegate?.paneChromeView(self, didMovePrompt: id, by: offset)
        }
        if isSplit {
            addSubview(statusIcon)
            addSubview(titleLabel)
            addSubview(closeButton)
            addSubview(hiddenButton)
        }
        addSubview(borderView)
        applyTheme()
    }

    func applyTheme() {
        layer?.backgroundColor = Theme.surface(Theme.terminal).cgColor
        showFocus()
        // The padding comes with the theme.
        needsLayout = true
    }

    private func showFocus() {
        titleLabel.textColor = isFocused ? Theme.text : Theme.mutedText
        DoneRing.update(borderView.layer, status: status, width: 3, otherwise: (borderColor(focused: isFocused), 1))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func update(title: String, focused: Bool, status: AgentStatus) {
        let iconChanged = (self.status == .noAgent) != (status == .noAgent)
        let justFinished = status == .done && self.status != .done
        self.status = status
        isFocused = focused
        titleLabel.stringValue = title
        statusIcon.update(status)
        footer.resumeBar.isHidden = delegate?.paneChromeViewOffersResume(self) != true
        showFocus()
        if justFinished {
            DoneRing.pulse(borderView.layer)
        }
        refreshQueue()
        refreshGit()
        if iconChanged {
            needsLayout = true
        }
    }

    /// Also the offer to continue, because both follow what Claude tells its status line.
    func refreshGit() {
        footer.continueBar.update(delegate?.paneChromeViewLimitState(self))
        let git = delegate?.paneChromeViewGit(self) ?? PaneGitBarState(
            status: nil, commitsAhead: 0, sharedWith: nil, inGitFolder: false, visible: false
        )
        gitBar.update(
            status: git.status, commitsAhead: git.commitsAhead, sharedWith: git.sharedWith,
            inGitFolder: git.visible && git.inGitFolder, context: git.context
        )
        needsLayout = true
    }

    func refreshQueue() {
        let queue = delegate?.paneChromeViewQueue(self) ?? PromptQueue()
        let expanded = delegate?.paneChromeViewQueueExpanded(self) == true && !queue.items.isEmpty
        queueBar.update(queue, expanded: expanded)
        queueList.isHidden = !expanded
        if expanded {
            queueList.frame.size.width = bounds.width
            queueList.update(queue)
        }
        let composerOpen = delegate?.paneChromeViewComposerOpen(self) == true
        composer.isHidden = !composerOpen
        if composerOpen {
            composer.setText(delegate?.paneChromeViewComposerText(self) ?? "")
        }
        needsLayout = true
    }

    func focusComposer() {
        composer.focus()
    }

    var selectedPrompt: UUID? { queueList.selectedID }

    func moveQueueSelection(by offset: Int) {
        queueList.moveSelection(by: offset)
    }

    private func borderColor(focused: Bool) -> NSColor {
        guard isSplit else { return Theme.hairline }
        if focused { return Theme.accentText.withAlphaComponent(0.7) }
        if status.isWaitingOrAsking, let mark = StatusMark(status) {
            return mark.color.withAlphaComponent(0.5)
        }
        return Theme.hairline
    }

    override func layout() {
        super.layout()
        borderView.frame = bounds
        let queue = delegate?.paneChromeViewQueue(self) ?? PromptQueue()
        let composerHeight: CGFloat = delegate?.paneChromeViewComposerOpen(self) == true ? 72 : 0
        let barHeight: CGFloat = queue.items.isEmpty ? 0 : 28
        let listHeight: CGFloat = (delegate?.paneChromeViewQueueExpanded(self) == true && barHeight > 0)
            ? queueList.preferredHeight : 0
        composer.frame.size.height = composerHeight
        queueBar.frame.size.height = barHeight
        queueList.frame.size.height = listHeight
        footer.frame = NSRect(x: 0, y: 0, width: bounds.width, height: footer.preferredHeight)
        footer.needsLayout = true
        let bottom = Self.inset + footer.preferredHeight
        if isSplit {
            contentView.frame = NSRect(
                x: Self.inset,
                y: bottom,
                width: max(0, bounds.width - Self.inset * 2),
                height: max(0, bounds.height - Self.headerHeight - bottom)
            )
        } else {
            contentView.frame = NSRect(
                x: Self.inset,
                y: bottom,
                width: max(0, bounds.width - Self.inset * 2),
                height: max(0, bounds.height - bottom - Self.inset)
            )
        }
        guard isSplit else { return }
        let header = Self.headerHeight
        let closeSize: CGFloat = 20
        let middle = bounds.height - header / 2
        closeButton.frame = NSRect(
            x: bounds.width - closeSize - 8, y: middle - closeSize / 2, width: closeSize, height: closeSize
        )
        let hasIcon = status != .noAgent
        let iconSize = StatusIconView.size
        statusIcon.frame = NSRect(
            x: 14, y: middle - iconSize / 2, width: iconSize, height: iconSize
        )
        statusIcon.isHidden = !hasIcon
        let hiddenWidth = hiddenButton.width
        hiddenButton.frame = NSRect(
            x: closeButton.frame.minX - 4 - hiddenWidth, y: middle - closeSize / 2, width: hiddenWidth, height: closeSize
        )
        let titleX: CGFloat = hasIcon ? 34 : 14
        let labelHeight = titleLabel.intrinsicContentSize.height
        titleLabel.frame = NSRect(
            x: titleX, y: middle - labelHeight / 2,
            width: max(0, hiddenButton.frame.minX - titleX - 8), height: labelHeight
        )
    }

    override func mouseDown(with event: NSEvent) {
        delegate?.paneChromeViewDidClick(self)
    }
}

/// Draws over the terminal without taking its clicks.
@MainActor
final class ClickThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
