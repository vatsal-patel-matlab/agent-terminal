import AppKit
import SwiftUI

/// AppKit wrapper so the workspace can show the dashboard in the main window.
@MainActor
final class DashboardHostView: NSView {
    private weak var content: NSView?

    func focus() {
        window?.makeFirstResponder(content)
    }

    func show(model: DashboardModelView, actions: DashboardActions, reviewBox: ViewBox, terminalBox: ViewBox) {
        let hosting = NSHostingView(rootView: DashboardView(
            model: model, actions: actions, reviewBox: reviewBox, terminalBox: terminalBox
        ))
        // The window decides the size, never the text of an agent.
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hosting)
        content = hosting
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: trailingAnchor),
            hosting.topAnchor.constraint(equalTo: topAnchor),
            hosting.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
}
