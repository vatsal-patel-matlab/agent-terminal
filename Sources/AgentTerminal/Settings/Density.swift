import AppKit

/// Every size that compact mode changes.
struct Density: Equatable {
    var tabStripHeight: CGFloat
    var tabHeight: CGFloat
    var paneHeaderHeight: CGFloat
    /// Between panes, and around them.
    var paneGap: CGFloat
    var sidebarPaneHeight: CGFloat
    var sidebarGroupHeight: CGFloat
    /// Above and below the text of a row on the Agents page.
    var agentRowPadding: CGFloat
    /// What an agent does is under its name, or behind it.
    var hasTwoLineRows: Bool
    /// Also without anything important on it.
    var alwaysShowsGitBar: Bool

    static let normal = Density(
        tabStripHeight: 44, tabHeight: 28, paneHeaderHeight: 32, paneGap: 8,
        sidebarPaneHeight: 42, sidebarGroupHeight: 28, agentRowPadding: 10, hasTwoLineRows: true, alwaysShowsGitBar: true
    )
    static let compact = Density(
        tabStripHeight: 34, tabHeight: 24, paneHeaderHeight: 24, paneGap: 4,
        sidebarPaneHeight: 24, sidebarGroupHeight: 24, agentRowPadding: 3, hasTwoLineRows: false, alwaysShowsGitBar: false
    )

    @MainActor static var current = normal
}
