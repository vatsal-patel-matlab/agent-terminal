import AppKit
import SwiftUI

/// Connects the button at the top right, the panel under it and the update check.
@MainActor
final class UpdatePopover: NSObject {
    private let updates: UpdateController
    private let button: UpdateButton
    private let workingAgents: () -> Int
    private let popover = NSPopover()

    init(updates: UpdateController, button: UpdateButton, workingAgents: @escaping () -> Int) {
        self.updates = updates
        self.button = button
        self.workingAgents = workingAgents
        super.init()
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        button.target = self
        button.action = #selector(toggle)
        updates.onChange = { [weak self] in self?.refreshButton() }
    }

    @objc private func toggle() {
        popover.isShown ? popover.performClose(nil) : show()
    }

    func checkNow() {
        if !popover.isShown { show() }
        Task { await updates.check(asked: true) }
    }

    private func show() {
        let content = NSHostingController(rootView: UpdateView(updates: updates, workingAgents: workingAgents))
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func refreshButton() {
        button.show(offersUpdate: !updates.newer.isEmpty)
        button.superview?.needsLayout = true
    }
}
