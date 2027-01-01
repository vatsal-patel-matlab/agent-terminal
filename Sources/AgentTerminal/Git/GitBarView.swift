import AgentCore
import AppKit

/// Slim Git line under the terminal. Hidden when the pane is not in a Git folder.
@MainActor
final class GitBarView: NSView {
    static let height: CGFloat = 26
    private static let branchRoom: CGFloat = 190

    var onReview: (() -> Void)?
    var onNewTask: (() -> Void)?

    private let branchIcon = NSImageView()
    private let branchLabel = NSTextField(labelWithString: "")
    private let worktreeMark = NSTextField(labelWithString: "worktree")
    private let countsLabel = NSTextField(labelWithString: "")
    private let warningLabel = NSTextField(labelWithString: "")
    private let contextLabel = NSTextField(labelWithString: "")
    private let reviewButton = NSButton(title: "Changes", target: nil, action: nil)
    private let newTaskButton = NSButton(title: "New task…", target: nil, action: nil)
    private var status = GitStatus.unknown
    private var commitsAhead = 0
    private var sharedWith: String?
    private var inGitFolder = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.hover.cgColor
        branchIcon.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .medium))
        branchIcon.contentTintColor = Theme.mutedText
        branchLabel.font = .systemFont(ofSize: 11, weight: .medium)
        branchLabel.lineBreakMode = .byTruncatingTail
        worktreeMark.font = .systemFont(ofSize: 10)
        worktreeMark.textColor = Theme.mutedText
        countsLabel.font = .systemFont(ofSize: 11)
        countsLabel.lineBreakMode = .byTruncatingTail
        warningLabel.font = .systemFont(ofSize: 11, weight: .medium)
        warningLabel.textColor = Theme.statusPermission
        warningLabel.lineBreakMode = .byTruncatingTail
        contextLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        [reviewButton, newTaskButton].forEach(Self.styleInline)
        reviewButton.target = self
        reviewButton.action = #selector(pressReview)
        reviewButton.setAccessibilityLabel("Changes")
        newTaskButton.target = self
        newTaskButton.action = #selector(pressNewTask)
        newTaskButton.setAccessibilityLabel("New task")
        [branchIcon, branchLabel, worktreeMark, countsLabel, warningLabel, contextLabel, reviewButton, newTaskButton].forEach(addSubview)
        isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func update(status: GitStatus?, commitsAhead: Int, sharedWith: String?, inGitFolder: Bool, context: ContextUsage?) {
        self.inGitFolder = inGitFolder
        isHidden = !inGitFolder
        guard inGitFolder else { return }
        self.status = status ?? .unknown
        self.commitsAhead = commitsAhead
        self.sharedWith = sharedWith
        let branch = GitBarText.displayBranch(self.status.branch)
        branchLabel.stringValue = branch
        branchLabel.textColor = Theme.text
        branchLabel.toolTip = self.status.branch
        worktreeMark.isHidden = !GitBarText.isClaudeWorktreeBranch(self.status.branch)
        countsLabel.textColor = Theme.mutedText
        let warning = sharedWith.map { "⚠ \($0)" }
        warningLabel.stringValue = warning ?? ""
        warningLabel.isHidden = warning == nil
        newTaskButton.isHidden = warning == nil
        let line = GitBarText.line(status: self.status, commitsAhead: commitsAhead, sharedWith: sharedWith)
        toolTip = [line, context?.spoken].compactMap { $0 }.joined(separator: "  ")
        let spoken = GitBarText.spoken(status: self.status, commitsAhead: commitsAhead, sharedWith: sharedWith)
        setAccessibilityLabel([spoken, context?.spoken].compactMap { $0 }.joined(separator: ", "))
        contextLabel.stringValue = context.map { $0.isNearlyFull ? "⚠ \($0.text)" : $0.text } ?? ""
        contextLabel.textColor = context?.isNearlyFull == true ? Theme.statusPermission : Theme.mutedText
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard inGitFolder else { return }
        let reviewWidth: CGFloat = 62
        reviewButton.frame = NSRect(x: bounds.width - reviewWidth - 8, y: 3, width: reviewWidth, height: 20)
        var right = reviewButton.frame.minX - 6
        if !newTaskButton.isHidden {
            let taskWidth: CGFloat = 78
            newTaskButton.frame = NSRect(x: right - taskWidth, y: 3, width: taskWidth, height: 20)
            right = newTaskButton.frame.minX - 6
        } else {
            newTaskButton.frame = .zero
        }
        right = placeContext(before: right)
        let branchWidth = min(160, max(24, ceil(branchLabel.intrinsicContentSize.width) + 4))
        branchIcon.frame = NSRect(x: 9, y: 6, width: 14, height: 14)
        branchLabel.frame = NSRect(x: 27, y: 5, width: branchWidth, height: 16)
        var x = branchLabel.frame.maxX + 10
        if worktreeMark.isHidden {
            worktreeMark.frame = .zero
        } else {
            let markWidth = worktreeMark.intrinsicContentSize.width
            worktreeMark.frame = NSRect(x: x, y: 6, width: markWidth, height: 14)
            x = worktreeMark.frame.maxX + 8
        }
        if !warningLabel.isHidden {
            warningLabel.frame = NSRect(x: x, y: 5, width: max(0, right - x), height: 16)
            countsLabel.frame = .zero
            countsLabel.isHidden = true
            return
        }
        countsLabel.isHidden = false
        countsLabel.stringValue = countsText(available: max(0, right - x))
        countsLabel.frame = NSRect(x: x, y: 5, width: max(0, right - x), height: 16)
    }

    /// Leaves room for the branch. In a narrow pane only the tooltip and the Agents page tell the context.
    private func placeContext(before right: CGFloat) -> CGFloat {
        let width = ceil(contextLabel.intrinsicContentSize.width)
        contextLabel.isHidden = contextLabel.stringValue.isEmpty || right - width < Self.branchRoom
        guard !contextLabel.isHidden else { return right }
        contextLabel.frame = NSRect(x: right - width, y: 5, width: width, height: 16)
        return contextLabel.frame.minX - 10
    }

    override func mouseDown(with event: NSEvent) {
        onReview?()
    }

    @objc private func pressReview() { onReview?() }
    @objc private func pressNewTask() { onNewTask?() }

    /// Drops words first, then commits. Branch and Review stay.
    private func countsText(available: CGFloat) -> String {
        let full = compactCounts(words: true, commits: true)
        if width(of: full) <= available { return full }
        let noWords = compactCounts(words: false, commits: true)
        if width(of: noWords) <= available { return noWords }
        return compactCounts(words: false, commits: false)
    }

    private func compactCounts(words: Bool, commits: Bool) -> String {
        if status.kind != .ready, status.kind != .noBranch {
            return GitBarText.line(status: status, commitsAhead: commitsAhead, sharedWith: nil)
        }
        var parts: [String] = []
        if status.kind == .noBranch {
            parts.append(GitBarText.stateOrBranch(status))
        }
        if status.changedCount > 0 {
            parts.append(words ? "\(status.changedCount) changed" : "\(status.changedCount)")
        }
        if status.newCount > 0 {
            parts.append(words ? "\(status.newCount) new" : "+\(status.newCount)")
        }
        if commits, commitsAhead > 0 {
            let noun = commitsAhead == 1 ? "commit" : "commits"
            parts.append(words ? "\(commitsAhead) \(noun)" : "↑\(commitsAhead)")
        }
        if parts.isEmpty { return "No changes" }
        return parts.joined(separator: ", ")
    }

    private func width(of text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width
    }

    private static func styleInline(_ button: NSButton) {
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.contentTintColor = Theme.accentText
    }
}
