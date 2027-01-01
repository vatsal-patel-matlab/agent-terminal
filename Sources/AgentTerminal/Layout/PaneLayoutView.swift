import AgentCore
import AppKit

struct PaneDropTarget: Equatable {
    let paneID: PaneID
    let edge: FocusDirection
}

@MainActor
protocol PaneLayoutViewDelegate: AnyObject {
    func paneLayoutView(_ view: PaneLayoutView, didSelect paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didRequestClose paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, titleOf paneID: PaneID) -> String
    func paneLayoutView(_ view: PaneLayoutView, statusOf paneID: PaneID) -> AgentStatus
    func paneLayoutView(_ view: PaneLayoutView, sessionFor paneID: PaneID) -> TerminalPaneSession?
    func paneLayoutView(_ view: PaneLayoutView, didResizeSplitBefore paneID: PaneID, ratio: Double)
    func paneLayoutView(_ view: PaneLayoutView, queueOf paneID: PaneID) -> PromptQueue
    func paneLayoutView(_ view: PaneLayoutView, didToggleQueue paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didPauseQueue paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didResumeQueue paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didSendNow paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didSendAgain paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didRemoveFirst paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didAddPrompt paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didRemovePrompt id: UUID, paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didEditPrompt id: UUID, paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, queueExpanded paneID: PaneID) -> Bool
    func paneLayoutView(_ view: PaneLayoutView, composerOpen paneID: PaneID) -> Bool
    func paneLayoutView(_ view: PaneLayoutView, composerText paneID: PaneID) -> String
    func paneLayoutView(_ view: PaneLayoutView, composerChanged text: String, paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didCloseComposer paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didMovePrompt id: UUID, by offset: Int, paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, gitOf paneID: PaneID) -> PaneGitBarState
    func paneLayoutView(_ view: PaneLayoutView, didRequestReview paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, didRequestNewTask paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, offersResume paneID: PaneID) -> Bool
    func paneLayoutView(_ view: PaneLayoutView, didAnswerResume resume: Bool, paneID: PaneID)
    func paneLayoutView(_ view: PaneLayoutView, limitStateOf paneID: PaneID) -> LimitContinue.State?
    func paneLayoutView(_ view: PaneLayoutView, didAnswerContinue continues: Bool, paneID: PaneID)
    func paneLayoutViewDidRequestAllPanes(_ view: PaneLayoutView)
}

@MainActor
final class PaneLayoutView: NSView, Themed {
    weak var delegate: PaneLayoutViewDelegate?
    private let hostView = NSView()
    private let dropHighlight = ClickThroughView()
    private var shownStage: PaneStage?
    private var gapConstraints: [NSLayoutConstraint] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        hostView.translatesAutoresizingMaskIntoConstraints = false
        hostView.wantsLayer = true
        addSubview(hostView)
        gapConstraints = [
            hostView.leadingAnchor.constraint(equalTo: leadingAnchor),
            trailingAnchor.constraint(equalTo: hostView.trailingAnchor),
            bottomAnchor.constraint(equalTo: hostView.bottomAnchor),
        ]
        NSLayoutConstraint.activate(gapConstraints + [hostView.topAnchor.constraint(equalTo: topAnchor)])
        applyDensity()
        dropHighlight.wantsLayer = true
        dropHighlight.layer?.cornerRadius = Theme.paneRadius
        dropHighlight.layer?.borderWidth = 1.5
        dropHighlight.isHidden = true
        addSubview(dropHighlight)
        applyTheme()
    }

    func applyTheme() {
        dropHighlight.layer?.backgroundColor = Theme.accentText.withAlphaComponent(0.2).cgColor
        dropHighlight.layer?.borderColor = Theme.accentText.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func applyDensity() {
        gapConstraints.forEach { $0.constant = Theme.paneGap }
        splitViews(in: hostView).forEach { $0.adjustSubviews() }
    }

    private func splitViews(in view: NSView) -> [SplitView] {
        view.subviews.flatMap { ([$0 as? SplitView].compactMap { $0 }) + splitViews(in: $0) }
    }

    /// Rebuilds only when the arrangement changed, so typing and selections are not disturbed.
    /// Returns true if it rebuilt.
    func show(_ stage: PaneStage, focused: PaneID, animated: Bool) -> Bool {
        let isSame = shownStage?.hasSameShape(as: stage) == true
        if !isSame {
            if animated, shownStage != nil { fadeToNextPanes() }
            rebuild(stage)
        }
        shownStage = stage
        updatePanes(stage, focused: focused)
        return !isSame
    }

    private static let fadeKey = "panes"

    /// Core Animation fades a picture of the old panes. The new ones are there at once in their final size,
    /// so each shell hears of one size and typing never waits.
    private func fadeToNextPanes() {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = Motion.duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        hostView.layer?.add(fade, forKey: Self.fadeKey)
    }

    /// The pane under the mouse and the side a dragged tab would go to.
    func dropTarget(at windowPoint: NSPoint) -> PaneDropTarget? {
        guard let chrome = paneViews(in: hostView).first(where: {
            $0.bounds.contains($0.convert(windowPoint, from: nil))
        }), chrome.bounds.width > 0, chrome.bounds.height > 0 else { return nil }
        let point = chrome.convert(windowPoint, from: nil)
        let edge = FocusDirection.nearestEdge(
            x: point.x / chrome.bounds.width,
            y: 1 - point.y / chrome.bounds.height
        )
        return PaneDropTarget(paneID: chrome.paneID, edge: edge)
    }

    func chrome(of paneID: PaneID) -> PaneChromeView? {
        paneViews(in: hostView).first { $0.paneID == paneID }
    }

    func showDropHighlight(_ target: PaneDropTarget?) {
        guard let target, let chrome = paneViews(in: hostView).first(where: { $0.paneID == target.paneID }) else {
            dropHighlight.isHidden = true
            return
        }
        let pane = convert(chrome.bounds, from: chrome)
        let edge: CGRectEdge
        switch target.edge {
        case .left: edge = .minXEdge
        case .right: edge = .maxXEdge
        case .up: edge = .maxYEdge
        case .down: edge = .minYEdge
        }
        let size = (target.edge.axis == .vertical ? pane.width : pane.height) / 2
        dropHighlight.frame = pane.divided(atDistance: size, from: edge).slice.insetBy(dx: 4, dy: 4)
        dropHighlight.isHidden = false
    }

    private func paneViews(in view: NSView) -> [PaneChromeView] {
        view.subviews.flatMap { child in
            (child as? PaneChromeView).map { [$0] } ?? paneViews(in: child)
        }
    }

    private func rebuild(_ stage: PaneStage) {
        hostView.subviews.forEach { $0.removeFromSuperview() }
        let built = build(node: stage.root, isSplit: stage.hasHeader)
        built.frame = hostView.bounds
        built.autoresizingMask = [.width, .height]
        hostView.addSubview(built)
    }

    override func layout() {
        super.layout()
        for subview in hostView.subviews {
            subview.frame = hostView.bounds
        }
    }

    private func build(node: PaneTreeNode, isSplit: Bool) -> NSView {
        switch node {
        case .leaf(let paneID):
            return makePaneHost(paneID: paneID, isSplit: isSplit)
        case .branch(let axis, let ratio, let first, let second):
            let split = SplitView(axis: axis, ratio: ratio, firstPaneAfterDivider: second.firstPane)
            split.ratioDelegate = self
            let firstView = build(node: first, isSplit: isSplit)
            let secondView = build(node: second, isSplit: isSplit)
            split.addArrangedSubview(firstView)
            split.addArrangedSubview(secondView)
            split.setPositionFromRatio()
            return split
        }
    }

    private func makePaneHost(paneID: PaneID, isSplit: Bool) -> NSView {
        let container = PaneChromeView(paneID: paneID, isSplit: isSplit)
        container.delegate = self
        return container
    }

    /// Also takes the terminal back from the Agents page.
    private func attachTerminal(to chrome: PaneChromeView) {
        guard let term = delegate?.paneLayoutView(self, sessionFor: chrome.paneID)?.view,
              term.superview !== chrome.contentView
        else { return }
        term.translatesAutoresizingMaskIntoConstraints = false
        chrome.contentView.addSubview(term)
        NSLayoutConstraint.activate([
            term.leadingAnchor.constraint(equalTo: chrome.contentView.leadingAnchor),
            term.trailingAnchor.constraint(equalTo: chrome.contentView.trailingAnchor),
            term.topAnchor.constraint(equalTo: chrome.contentView.topAnchor),
            term.bottomAnchor.constraint(equalTo: chrome.contentView.bottomAnchor),
        ])
    }

    private func updatePanes(_ stage: PaneStage, focused: PaneID) {
        for chrome in paneViews(in: hostView) {
            attachTerminal(to: chrome)
            chrome.update(
                title: delegate?.paneLayoutView(self, titleOf: chrome.paneID) ?? "",
                focused: chrome.paneID == focused,
                status: delegate?.paneLayoutView(self, statusOf: chrome.paneID) ?? .noAgent
            )
            chrome.hiddenCount = stage.hiddenCount
        }
    }
}

extension PaneLayoutView: PaneChromeViewDelegate {
    func paneChromeViewDidClick(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didSelect: view.paneID)
    }

    func paneChromeViewDidRequestClose(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didRequestClose: view.paneID)
    }

    func paneChromeViewQueue(_ view: PaneChromeView) -> PromptQueue {
        delegate?.paneLayoutView(self, queueOf: view.paneID) ?? PromptQueue()
    }

    func paneChromeViewDidToggleQueue(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didToggleQueue: view.paneID)
    }

    func paneChromeViewDidPauseQueue(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didPauseQueue: view.paneID)
    }

    func paneChromeViewDidResumeQueue(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didResumeQueue: view.paneID)
    }

    func paneChromeViewDidSendNow(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didSendNow: view.paneID)
    }

    func paneChromeViewDidSendAgain(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didSendAgain: view.paneID)
    }

    func paneChromeViewDidRemoveFirst(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didRemoveFirst: view.paneID)
    }

    func paneChromeViewDidAddPrompt(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didAddPrompt: view.paneID)
    }

    func paneChromeView(_ view: PaneChromeView, didRemovePrompt id: UUID) {
        delegate?.paneLayoutView(self, didRemovePrompt: id, paneID: view.paneID)
    }

    func paneChromeView(_ view: PaneChromeView, didEditPrompt id: UUID) {
        delegate?.paneLayoutView(self, didEditPrompt: id, paneID: view.paneID)
    }

    func paneChromeViewQueueExpanded(_ view: PaneChromeView) -> Bool {
        delegate?.paneLayoutView(self, queueExpanded: view.paneID) ?? false
    }

    func paneChromeViewComposerOpen(_ view: PaneChromeView) -> Bool {
        delegate?.paneLayoutView(self, composerOpen: view.paneID) ?? false
    }

    func paneChromeViewComposerText(_ view: PaneChromeView) -> String {
        delegate?.paneLayoutView(self, composerText: view.paneID) ?? ""
    }

    func paneChromeView(_ view: PaneChromeView, composerChanged text: String) {
        delegate?.paneLayoutView(self, composerChanged: text, paneID: view.paneID)
    }

    func paneChromeViewDidCloseComposer(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didCloseComposer: view.paneID)
    }

    func paneChromeView(_ view: PaneChromeView, didMovePrompt id: UUID, by offset: Int) {
        delegate?.paneLayoutView(self, didMovePrompt: id, by: offset, paneID: view.paneID)
    }

    func paneChromeViewSelectedPrompt(_ view: PaneChromeView) -> UUID? {
        view.selectedPrompt
    }

    func paneChromeViewGit(_ view: PaneChromeView) -> PaneGitBarState {
        delegate?.paneLayoutView(self, gitOf: view.paneID) ?? PaneGitBarState(
            status: nil, commitsAhead: 0, sharedWith: nil, inGitFolder: false, visible: false
        )
    }

    func paneChromeViewDidRequestReview(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didRequestReview: view.paneID)
    }

    func paneChromeViewDidRequestNewTask(_ view: PaneChromeView) {
        delegate?.paneLayoutView(self, didRequestNewTask: view.paneID)
    }

    func paneChromeViewOffersResume(_ view: PaneChromeView) -> Bool {
        delegate?.paneLayoutView(self, offersResume: view.paneID) ?? false
    }

    func paneChromeView(_ view: PaneChromeView, didAnswerResume resume: Bool) {
        delegate?.paneLayoutView(self, didAnswerResume: resume, paneID: view.paneID)
    }

    func paneChromeViewLimitState(_ view: PaneChromeView) -> LimitContinue.State? {
        delegate?.paneLayoutView(self, limitStateOf: view.paneID)
    }

    func paneChromeView(_ view: PaneChromeView, didAnswerContinue continues: Bool) {
        delegate?.paneLayoutView(self, didAnswerContinue: continues, paneID: view.paneID)
    }

    func paneChromeViewDidRequestAllPanes(_ view: PaneChromeView) {
        delegate?.paneLayoutViewDidRequestAllPanes(self)
    }
}

extension PaneLayoutView: SplitViewDelegate {
    func splitViewDidResize(_ splitView: SplitView, paneID: PaneID, ratio: Double) {
        delegate?.paneLayoutView(self, didResizeSplitBefore: paneID, ratio: ratio)
    }
}
