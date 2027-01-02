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
    private let claudeIcon = NSImageView()
    /// A mark that is hard to miss, because it is about what Claude may reach.
    private lazy var claudeBadge = NSStackView(views: [claudeIcon, claudeLabel])
    private let problemIcon = NSImageView()
    private lazy var retry = NSButton(title: "Try Again", target: self, action: #selector(retryPressed))
    private lazy var problemStack = NSStackView(views: [problemIcon, problemLabel, retry])
    private lazy var back = button("chevron.left", "Back (⌘[)") { $0.goBack() }
    private lazy var forward = button("chevron.right", "Forward (⌘])") { $0.goForward() }
    /// Keeps its room when idle, so the address does not change width.
    private let spinner = NSProgressIndicator()
    /// In the place of the spinner when nothing may move.
    private let stillSign = NSImageView()
    var onReload: () -> Void = {}
    var onAddress: (String) -> Void = { _ in }
    var onClose: () -> Void = {}
    var showsClaude = false {
        didSet { claudeBadge.isHidden = !showsClaude }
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
        buildClaudeBadge()
        buildProblem()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.setAccessibilityLabel("Loading")
        stillSign.image = NSImage(systemSymbolName: "hourglass", accessibilityDescription: nil)
        stillSign.toolTip = "Loading"
        showLoading()
        buildLayout()
        applyTheme()
    }

    func applyTheme() {
        claudeLabel.textColor = Theme.text
        claudeIcon.contentTintColor = Theme.accentText
        claudeBadge.layer?.backgroundColor = Theme.selectedTab.cgColor
        claudeBadge.layer?.borderColor = Theme.accentText.cgColor
        problemIcon.contentTintColor = Theme.statusFailed
        problemLabel.textColor = Theme.text
        stillSign.contentTintColor = Theme.mutedText
    }

    private func buildClaudeBadge() {
        claudeIcon.image = NSImage(systemSymbolName: "sparkle", accessibilityDescription: nil)
        claudeBadge.spacing = 4
        claudeBadge.edgeInsets = NSEdgeInsets(top: 3, left: 7, bottom: 3, right: 7)
        claudeBadge.wantsLayer = true
        claudeBadge.layer?.cornerRadius = Theme.controlRadius
        claudeBadge.layer?.borderWidth = 1
        for view in [claudeBadge, claudeIcon, claudeLabel] { view.toolTip = "Change this in Settings" }
        claudeBadge.setHuggingPriority(.required, for: .horizontal)
        claudeBadge.isHidden = true
    }

    private func buildProblem() {
        problemIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "Problem")?
            .withSymbolConfiguration(.init(pointSize: 28, weight: .regular))
        problemLabel.alignment = .center
        retry.bezelStyle = .rounded
        problemStack.orientation = .vertical
        problemStack.spacing = 12
        problemStack.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    private func buildLayout() {
        back.isEnabled = false
        forward.isEnabled = false
        let buttons = [back, forward, button("arrow.clockwise", "Reload (⌘R)") { [weak self] _ in self?.onReload() }]
        let outside = button("arrow.up.forward.app", Self.openOutsideLabel) { page in
            if let url = page.url { NSWorkspace.shared.open(url) }
        }
        address.setContentHuggingPriority(.defaultLow, for: .horizontal)
        address.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: buttons + [address, spinner, claudeBadge, outside])
        bar.spacing = 4
        bar.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        for view in [bar, webView, problemStack, stillSign] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            stillSign.centerXAnchor.constraint(equalTo: spinner.centerXAnchor),
            stillSign.centerYAnchor.constraint(equalTo: spinner.centerYAnchor),
            bar.topAnchor.constraint(equalTo: topAnchor),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: Self.barHeight),
            webView.topAnchor.constraint(equalTo: bar.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor),
            problemStack.centerXAnchor.constraint(equalTo: webView.centerXAnchor),
            problemStack.centerYAnchor.constraint(equalTo: webView.centerYAnchor),
            problemLabel.widthAnchor.constraint(lessThanOrEqualTo: webView.widthAnchor, constant: -40),
        ])
    }

    private func button(_ symbol: String, _ label: String, action: @escaping (WKWebView) -> Void) -> StripIconButton {
        let button = StripIconButton(symbol: symbol, label: label, pointSize: 12) { [weak self] in
            guard let self else { return }
            action(webView)
        }
        button.widthAnchor.constraint(equalToConstant: Self.buttonSize).isActive = true
        button.heightAnchor.constraint(equalToConstant: Self.buttonSize).isActive = true
        return button
    }

    /// Text that the user is typing stays.
    func update(address url: URL?, problem: String?, canRetry: Bool) {
        if address.currentEditor() == nil { address.stringValue = url?.absoluteString ?? "" }
        back.isEnabled = webView.canGoBack
        forward.isEnabled = webView.canGoForward
        showLoading()
        showProblem(problem, canRetry: canRetry)
    }

    func showProblem(_ text: String?, canRetry: Bool = false) {
        problemLabel.stringValue = text ?? ""
        retry.isHidden = !canRetry
        problemStack.isHidden = text == nil
        webView.isHidden = text != nil
    }

    private func showLoading() {
        let isLoading = webView.isLoading
        let spins = isLoading && Motion.isAllowed
        spinner.alphaValue = spins ? 1 : 0
        spinner.setAccessibilityElement(isLoading)
        stillSign.isHidden = !isLoading || spins
        if spins { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }

    var addressText: String { address.stringValue }

    func focusAddress() {
        address.selectText(nil)
    }

    @objc private func retryPressed() {
        onReload()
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
