import AppKit
import WebKit

/// The toolbar above the page, and the keys that work while the browser has the keyboard.
@MainActor
final class BrowserPageView: NSView, Themed {
    static let openOutsideLabel = "Open in Your Normal Browser"
    private static let barHeight: CGFloat = 40
    private static let buttonSize: CGFloat = 28

    private let webView: WKWebView
    private let address = NSTextField(string: "")
    private let problemLabel = NSTextField(wrappingLabelWithString: "")
    private let claudeLabel = NSTextField(labelWithString: "Claude can use this")
    var onReload: () -> Void = {}
    var onAddress: (String) -> Void = { _ in }
    var onClose: () -> Void = {}
    var showsClaude = false {
        didSet { claudeLabel.isHidden = !showsClaude }
    }

    init(webView: WKWebView) {
        self.webView = webView
        super.init(frame: webView.frame)
        address.placeholderString = "Search or type an address, such as localhost:3000"
        address.setAccessibilityLabel("Address")
        address.font = .systemFont(ofSize: 12)
        address.bezelStyle = .roundedBezel
        address.cell?.isScrollable = true
        address.cell?.sendsActionOnEndEditing = false
        address.target = self
        address.action = #selector(addressEntered)
        claudeLabel.font = .systemFont(ofSize: 11, weight: .medium)
        claudeLabel.toolTip = "Change this in Settings"
        claudeLabel.isHidden = true
        problemLabel.alignment = .center
        problemLabel.isHidden = true
        buildLayout()
        applyTheme()
    }

    func applyTheme() {
        claudeLabel.textColor = Theme.mutedText
        problemLabel.textColor = Theme.text
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    private func buildLayout() {
        let buttons = [
            button("chevron.left", "Back (⌘[)") { $0.goBack() },
            button("chevron.right", "Forward (⌘])") { $0.goForward() },
            button("arrow.clockwise", "Reload (⌘R)") { [weak self] _ in self?.onReload() },
        ]
        let outside = button("arrow.up.forward.app", Self.openOutsideLabel) { page in
            if let url = page.url { NSWorkspace.shared.open(url) }
        }
        address.setContentHuggingPriority(.defaultLow, for: .horizontal)
        address.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: buttons + [address, claudeLabel, outside])
        bar.spacing = 4
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        for view in [bar, webView, problemLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: topAnchor),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: Self.barHeight),
            webView.topAnchor.constraint(equalTo: bar.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor),
            problemLabel.centerXAnchor.constraint(equalTo: webView.centerXAnchor),
            problemLabel.centerYAnchor.constraint(equalTo: webView.centerYAnchor),
            problemLabel.widthAnchor.constraint(lessThanOrEqualTo: webView.widthAnchor, constant: -40),
        ])
    }

    private func button(_ symbol: String, _ label: String, action: @escaping (WKWebView) -> Void) -> NSView {
        let button = StripIconButton(symbol: symbol, label: label, pointSize: 12) { [weak self] in
            guard let self else { return }
            action(webView)
        }
        button.widthAnchor.constraint(equalToConstant: Self.buttonSize).isActive = true
        button.heightAnchor.constraint(equalToConstant: Self.buttonSize).isActive = true
        return button
    }

    /// Text that the user is typing stays.
    func update(address url: URL?, problem: String?) {
        if address.currentEditor() == nil { address.stringValue = url?.absoluteString ?? "" }
        showProblem(problem)
    }

    func showProblem(_ text: String?) {
        problemLabel.stringValue = text ?? ""
        problemLabel.isHidden = text == nil
        webView.isHidden = text != nil
    }

    var addressText: String { address.stringValue }

    func focusAddress() {
        address.selectText(nil)
    }

    @objc private func addressEntered() {
        onAddress(address.stringValue)
    }

    /// macOS offers each shortcut to every view, so only the browser with the keyboard may take it.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command, let current = window?.firstResponder as? NSView, current.isDescendant(of: self) else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "l": focusAddress()
        // Otherwise this would close the terminal tab.
        case "w": onClose()
        case "r": onReload()
        case "[": webView.goBack()
        case "]": webView.goForward()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}
