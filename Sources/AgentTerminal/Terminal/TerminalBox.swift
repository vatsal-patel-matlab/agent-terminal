import AppKit

/// A terminal and its mini-map. They move together between a tab and the Agents page.
@MainActor
final class TerminalBox: NSView {
    /// In a narrower pane the text needs all the room.
    private static let minWidth: CGFloat = 360

    private let terminalView: AgentTerminalView
    private var miniMap: MiniMapView?

    init(terminalView: AgentTerminalView) {
        self.terminalView = terminalView
        super.init(frame: .zero)
        addSubview(terminalView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var showsMiniMap: Bool {
        get { miniMap != nil }
        set {
            guard newValue != showsMiniMap else { return }
            miniMap?.removeFromSuperview()
            miniMap = newValue ? MiniMapView(terminalView: terminalView) : nil
            terminalView.miniMap = miniMap
            if let miniMap { addSubview(miniMap) }
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        // A terminal without a size would wrap its whole text to nothing.
        guard bounds.width > 0, bounds.height > 0 else { return }
        let mapWidth = miniMap != nil && bounds.width >= Self.minWidth ? MiniMapView.width : 0
        miniMap?.frame = NSRect(x: bounds.width - mapWidth, y: 0, width: mapWidth, height: bounds.height)
        let frame = NSRect(x: 0, y: 0, width: bounds.width - mapWidth, height: bounds.height)
        if terminalView.frame != frame { terminalView.frame = frame }
    }
}
