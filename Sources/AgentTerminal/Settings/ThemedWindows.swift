import AppKit

/// A view that keeps colours of the theme, such as a layer colour. It sets them here, at the start and after each
/// change. Views that only draw need this too, to be drawn again. SwiftUI views follow the theme by themselves.
@MainActor
protocol Themed: AnyObject {
    func applyTheme()
}

/// The windows that have the look of the theme. Alerts and file dialogs keep the look of the Mac.
@MainActor
enum ThemedWindows {
    private static let windows = NSHashTable<NSWindow>.weakObjects()

    /// Once for each new window.
    static func add(_ window: NSWindow) {
        windows.add(window)
        window.titlebarAppearsTransparent = true
        paint(window)
    }

    static func themeChanged() {
        for window in windows.allObjects {
            paint(window)
            window.contentView.map(applyTheme)
        }
    }

    static func applyTheme(to view: NSView) {
        (view as? Themed)?.applyTheme()
        view.subviews.forEach(applyTheme)
    }

    private static func paint(_ window: NSWindow) {
        window.appearance = Theme.appearance
        window.backgroundColor = !window.isOpaque ? .clear : window is MainWindow ? Theme.window : Theme.raised
    }
}
