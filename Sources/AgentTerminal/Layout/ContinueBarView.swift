import AgentCore
import AppKit

/// The slim bar under a terminal whose agent stopped at the usage limit.
@MainActor
final class ContinueBarView: PaneNoticeBar {
    /// True to continue after the reset, false to cancel that.
    var onAnswer: ((Bool) -> Void)?
    private let button = NSButton(title: "", target: nil, action: nil)
    private var isWaiting = false

    init() {
        super.init(text: "", buttons: [button])
        button.target = self
        button.action = #selector(press)
        setAccessibilityLabel("Usage limit")
    }

    /// Hidden when there is nothing to press.
    func update(_ state: LimitContinue.State?) {
        let now = Date()
        guard let state, let title = state.button(now: now) else {
            isHidden = true
            return
        }
        isHidden = false
        isWaiting = state.isWaiting
        label.stringValue = state.note(now: now)
        button.title = title
        button.setAccessibilityLabel(state.spokenButton(now: now))
        needsLayout = true
    }

    @objc private func press() { onAnswer?(!isWaiting) }
}
