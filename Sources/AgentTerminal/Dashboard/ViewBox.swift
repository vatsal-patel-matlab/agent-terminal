import AppKit
import SwiftUI

/// Holds a view that also has a place outside the Agents page: the review or a terminal.
@MainActor
final class ViewBox: NSView {
    /// Nil empties the box.
    func take(_ view: NSView?) {
        guard subviews != [view].compactMap({ $0 }) else { return }
        subviews.forEach { $0.removeFromSuperview() }
        guard let view else { return }
        view.isHidden = false
        view.translatesAutoresizingMaskIntoConstraints = true
        addSubview(view)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        // A terminal without a size would wrap its whole text to nothing.
        guard bounds.width > 0, bounds.height > 0 else { return }
        subviews.forEach { $0.frame = bounds }
    }
}

struct ViewBoxView: NSViewRepresentable {
    let box: ViewBox

    func makeNSView(context: Context) -> ViewBox { box }
    func updateNSView(_ view: ViewBox, context: Context) {}
}
