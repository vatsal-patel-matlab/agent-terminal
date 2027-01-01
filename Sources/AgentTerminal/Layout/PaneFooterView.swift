import AppKit

/// Stacks the resume or continue bar and the Git bar above the queue views. It only lays out children.
@MainActor
final class PaneFooterView: NSView {
    let gitBar = GitBarView()
    let resumeBar = ResumeBarView()
    /// Never together with the resume bar: here Claude still runs.
    let continueBar = ContinueBarView()
    private weak var queueBar: NSView?
    private weak var queueList: NSView?
    private weak var composer: NSView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(gitBar)
        addSubview(resumeBar)
        addSubview(continueBar)
        gitBar.isHidden = true
        resumeBar.isHidden = true
        continueBar.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func attach(queueBar: NSView, queueList: NSView, composer: NSView) {
        self.queueBar = queueBar
        self.queueList = queueList
        self.composer = composer
        [queueList, queueBar, composer].forEach(addSubview)
        needsLayout = true
    }

    var preferredHeight: CGFloat {
        var height: CGFloat = 0
        if !gitBar.isHidden { height += GitBarView.height }
        height += noticeHeight
        if let queueBar, !queueBar.isHidden { height += queueBar.frame.height }
        if let queueList, !queueList.isHidden { height += queueList.frame.height }
        if let composer, !composer.isHidden { height += composer.frame.height }
        return height
    }

    private var noticeHeight: CGFloat {
        resumeBar.isHidden && continueBar.isHidden ? 0 : PaneNoticeBar.height
    }

    override func layout() {
        super.layout()
        var y: CGFloat = 0
        if let composer {
            let height = composer.isHidden ? 0 : composer.frame.height
            composer.frame = NSRect(x: 0, y: y, width: bounds.width, height: height)
            y += height
        }
        if let queueBar {
            let height = queueBar.isHidden ? 0 : queueBar.frame.height
            queueBar.frame = NSRect(x: 0, y: y, width: bounds.width, height: height)
            y += height
        }
        if let queueList {
            let height = queueList.isHidden ? 0 : queueList.frame.height
            queueList.frame = NSRect(x: 0, y: y, width: bounds.width, height: height)
            y += height
        }
        let gitHeight = gitBar.isHidden ? 0 : GitBarView.height
        gitBar.frame = NSRect(x: 0, y: y, width: bounds.width, height: gitHeight)
        for bar in [resumeBar, continueBar] {
            bar.frame = NSRect(x: 0, y: y + gitHeight, width: bounds.width, height: noticeHeight)
        }
    }
}
