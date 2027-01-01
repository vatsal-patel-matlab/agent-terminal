/// How wide the panels beside the terminals are. The terminals always keep a usable width.
public struct PanelWidths: Equatable, Sendable {
    public static let minTerminals = 280.0

    /// 0 when it is off, or when the window has no room for it.
    public let sidebar: Double
    public let gitPanel: Double

    /// The wanted widths, 0 for a panel that is closed. The Git panel gives way first, down to its minimum.
    public init(window: Double, sidebar: Double, gitPanel: Double, minGitPanel: Double) {
        let room = window - Self.minTerminals
        let sidebarRoom = gitPanel > 0 ? room - minGitPanel : room
        let fits = sidebar > 0 && sidebarRoom >= AppSettings.sidebarWidths.lowerBound
        let shown = fits ? min(sidebar, sidebarRoom) : 0
        self.sidebar = shown
        self.gitPanel = gitPanel > 0 ? max(minGitPanel, min(gitPanel, room - shown)) : 0
    }
}
