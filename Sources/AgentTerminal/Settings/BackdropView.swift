import AppKit

/// Behind everything in the main window: the blurred desktop, then the picture, then the colour of the theme.
/// Only used while the backgrounds are see-through.
@MainActor
final class BackdropView: NSView, Themed {
    private let blur = NSVisualEffectView()
    private let picture = NSView()
    private let tint = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        blur.material = .underWindowBackground
        blur.blendingMode = .behindWindow
        blur.state = .active
        picture.wantsLayer = true
        picture.layer?.contentsGravity = .resizeAspectFill
        picture.layer?.masksToBounds = true
        tint.wantsLayer = true
        for view in [blur, picture, tint] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        setAccessibilityElement(false)
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var blurs = true { didSet { blur.isHidden = !blurs } }

    var image: CGImage? { didSet { picture.layer?.contents = image } }

    func applyTheme() {
        isHidden = !Theme.isSeeThrough
        tint.layer?.backgroundColor = Theme.window.withAlphaComponent(Theme.opacity).cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
