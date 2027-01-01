import AgentCore
import AppKit
import ImageIO

/// Turns the settings into the look of the app: the theme, what is behind the main window, and the terminals.
@MainActor
final class AppearanceController {
    /// What all windows share. Without a change here, nothing is drawn again.
    private struct Shown: Equatable {
        var palette: ThemePalette
        var opacity: Double
        var padding: Double
    }

    /// Enough for a large screen. A photo in full size would only fill the memory.
    private nonisolated static let longestImageSide = 3840

    private let settings: SettingsStore
    private let backdrop = BackdropView()
    private weak var window: NSWindow?
    private var shown: Shown?
    private var imagePath: String?
    private var textSizes = TextSizes()
    private var macLook: NSKeyValueObservation?
    private var macOptions: NSObjectProtocol?

    init(settings: SettingsStore) {
        self.settings = settings
    }

    deinit {
        if let macOptions { NSWorkspace.shared.notificationCenter.removeObserver(macOptions) }
    }

    /// `onMacChange` is called when macOS switches between light and dark, or reduces transparency.
    func attach(to window: NSWindow, onMacChange: @escaping @MainActor () -> Void) {
        self.window = window
        if let content = window.contentView {
            backdrop.frame = content.bounds
            backdrop.autoresizingMask = [.width, .height]
            content.addSubview(backdrop, positioned: .below, relativeTo: nil)
        }
        macLook = NSApplication.shared.observe(\.effectiveAppearance) { _, _ in
            Task { @MainActor in onMacChange() }
        }
        macOptions = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in onMacChange() }
        }
    }

    /// Everything but the terminals.
    func showTheme() {
        let wanted = settings.settings
        backdrop.blurs = wanted.blursBehind
        showImage(wanted.backgroundImage)
        let new = Shown(
            palette: wanted.palette(macIsDark: Theme.macIsDark),
            opacity: wanted.shownOpacity(
                reducesTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            ),
            padding: wanted.padding
        )
        guard new != shown else { return }
        shown = new
        Theme.palette = new.palette
        Theme.opacity = new.opacity
        PaneChromeView.inset = new.padding
        window?.isOpaque = !Theme.isSeeThrough
        ThemedWindows.themeChanged()
        Log.settings.debug("theme shown id=\(new.palette.id, privacy: .public) opacity=\(new.opacity, privacy: .public)")
    }

    // MARK: Terminals

    func terminalLook(of pane: PaneID, textSize: Double) -> TerminalLook {
        let wanted = settings.settings
        return TerminalLook(
            palette: Theme.palette, isSeeThrough: Theme.isSeeThrough,
            font: TerminalFont.named(wanted.fontName, size: textSizes.size(of: pane, general: textSize)),
            lineSpacing: wanted.lineSpacing, cursorShape: wanted.cursorShape, cursorBlinks: wanted.cursorBlinks
        )
    }

    func changeTextSize(of pane: PaneID, by points: Double, general: Double) {
        textSizes.change(pane, by: points, general: general)
    }

    func resetTextSize(of pane: PaneID) {
        textSizes.reset(pane)
    }

    // MARK: Background image

    private func showImage(_ path: String?) {
        guard path != imagePath else { return }
        imagePath = path
        backdrop.image = nil
        guard let path else { return }
        Task { [weak self] in
            let image = await Self.readImage(path)
            guard let self, imagePath == path else { return }
            backdrop.image = image
            if image == nil { Log.settings.error("background image not shown reason=missing or not an image") }
        }
    }

    /// Nil for a missing file and for one that is not an image.
    nonisolated static func readImage(_ path: String) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestImageSide,
        ] as CFDictionary)
    }
}
