import AgentCore
import AppKit
import WebKit

/// One web page with its toolbar. Claude can use only the browser it opened, which starts without the user's logins.
@MainActor
final class BrowserPane: NSObject {
    /// Used until the pane is on screen. A page without a size cannot be read or clicked.
    private static let firstSize = NSRect(x: 0, y: 0, width: 1280, height: 800)
    private static let maxConsoleLines = 200
    private static let webKitErrors = "WebKitErrorDomain"
    private static let interruptedByPolicy = 102
    private static let maxConsoleLineLength = 1000

    let paneID: PaneID
    /// The terminal beside which it opened. New tabs and Git follow its folder.
    let origin: PaneID
    let isForClaude: Bool
    let webView: BrowserWebView
    let view: BrowserPaneView
    private(set) var console: [String] = []
    /// Why the last page did not load.
    private(set) var loadProblem: String?
    /// The page that did not load. WebKit forgets it, but Reload must try it again.
    private var failedURL: URL?
    private var openedURL: URL?
    /// Of the page that is shown, such as 404.
    private(set) var httpStatus: Int?
    var onFocus: () -> Void = {}
    var onTitle: (String) -> Void = { _ in }
    private var observations: [NSKeyValueObservation] = []

    init(paneID: PaneID, origin: PaneID, isForClaude: Bool) {
        self.paneID = paneID
        self.origin = origin
        self.isForClaude = isForClaude
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = isForClaude ? .nonPersistent() : .default()
        if #available(macOS 14, *) {
            // Claude also tests pages in a tab that is not in front.
            configuration.preferences.inactiveSchedulingPolicy = isForClaude ? .none : .suspend
        }
        webView = BrowserWebView(frame: Self.firstSize, configuration: configuration)
        view = BrowserPaneView(webView: webView, isForClaude: isForClaude)
        super.init()
        if isForClaude { recordConsole() }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        if #available(macOS 13.3, *) { webView.isInspectable = true }
        webView.onFocus = { [weak self] in self?.onFocus() }
        view.onFocus = { [weak self] in self?.onFocus() }
        view.onReload = { [weak self] in self?.reload() }
        view.onAddress = { [weak self] in self?.openTyped($0) }
        observations = [
            webView.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.pageChanged() } },
            webView.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.pageChanged() } },
            webView.observe(\.isLoading) { [weak self] _, _ in MainActor.assumeIsolated { self?.pageChanged() } },
        ]
    }

    func open(_ url: URL) {
        loadProblem = nil
        openedURL = url
        webView.load(URLRequest(url: url))
    }

    func reload() {
        if let failedURL { open(failedURL) } else { webView.reload() }
    }

    /// The keyboard stays in the address bar if it is there.
    func focus() {
        guard let window = view.window else { return }
        if let current = window.firstResponder as? NSView, current.isDescendant(of: view) { return }
        if webView.url == nil { view.focusAddress() } else { window.makeFirstResponder(webView) }
    }

    func close() {
        observations = []
        webView.stopLoading()
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        view.removeFromSuperview()
    }

    func note(_ line: String) {
        console.append(String(line.prefix(Self.maxConsoleLineLength)))
        if console.count > Self.maxConsoleLines { console.removeFirst() }
    }

    private func openTyped(_ text: String) {
        guard let url = BrowserAddress.urlOrSearch(from: text) else {
            view.showProblem("Only http and https addresses can be opened.")
            return
        }
        open(url)
        view.window?.makeFirstResponder(webView)
    }

    private func recordConsole() {
        let content = webView.configuration.userContentController
        content.add(self, name: BrowserScript.consoleHandler)
        content.addUserScript(WKUserScript(
            source: BrowserScript.recordConsole, injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
    }

    private func pageChanged() {
        view.update(address: failedURL ?? webView.url, problem: loadProblem)
        let title = webView.title ?? ""
        onTitle(title.isEmpty ? webView.url?.host ?? "" : title)
    }

    private func loadFailed(_ error: Error) {
        let error = error as NSError
        // Another page was opened first, or the address was refused before it loaded.
        let wasReplaced = error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
        let wasRefused = error.domain == Self.webKitErrors && error.code == Self.interruptedByPolicy
        if wasReplaced || wasRefused { return }
        loadProblem = error.localizedDescription
        failedURL = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? openedURL
        pageChanged()
        Log.browser.error("pane=\(self.paneID, privacy: .public) page failed code=\(error.code, privacy: .public)")
    }
}

extension BrowserPane: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let line = message.body as? String else { return }
        note(line)
    }
}

extension BrowserPane: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        // Other kinds would open another app, or a file of the user.
        if BrowserAddress.isWeb(url) || ["about", "blob", "data"].contains(url.scheme ?? "") { return .allow }
        note("blocked: a link that is not a web page")
        return .cancel
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        if response.isForMainFrame { httpStatus = (response.response as? HTTPURLResponse)?.statusCode }
        if response.canShowMIMEType { return .allow }
        loadProblem = "This file cannot be shown here. Use \(BrowserPaneView.openOutsideLabel)."
        pageChanged()
        return .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation) {
        loadProblem = nil
        failedURL = nil
        httpStatus = nil
        pageChanged()
    }

    /// For a port that browsers block, WebKit shows an empty page and reports no error.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation) {
        guard webView.url?.absoluteString == "about:blank" else { return }
        loadProblem = "This address cannot be opened. Browsers block some ports, so try another one."
        failedURL = openedURL
        pageChanged()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation, withError error: Error) {
        loadFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation, withError error: Error) {
        loadFailed(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loadProblem = "The page crashed. Reload it."
        pageChanged()
        Log.browser.error("pane=\(self.paneID, privacy: .public) page process ended")
    }
}

extension BrowserPane: WKUIDelegate {
    /// A link that wants a new window opens here.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url, BrowserAddress.isWeb(url) { webView.load(action.request) }
        return nil
    }

    func webView(
        _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo
    ) async {
        _ = await ask(message, kind: "alert", frame: frame, canCancel: false)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo
    ) async -> Bool {
        await ask(message, kind: "confirm", frame: frame, canCancel: true)
    }

    func webView(
        _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
        initiatedByFrame frame: WKFrameInfo
    ) async -> String? {
        let field = NSTextField(string: defaultText ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        return await ask(prompt, kind: "prompt", frame: frame, canCancel: true, field: field) ? field.stringValue : nil
    }

    func webView(
        _ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo
    ) async -> [URL]? {
        guard let window = view.window else { return nil }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        return await panel.beginSheetModal(for: window) == .OK ? panel.urls : nil
    }

    /// In Claude's browser a question would stop the page until the user comes, so it is cancelled and noted.
    private func ask(
        _ message: String, kind: String, frame: WKFrameInfo, canCancel: Bool, field: NSTextField? = nil
    ) async -> Bool {
        guard !isForClaude, let window = view.window else {
            let result = canCancel ? "cancelled. To accept, replace window.\(kind) with eval first" : "closed"
            note("\(kind) was \(result): \(message)")
            return false
        }
        let alert = NSAlert()
        alert.messageText = "\(frame.securityOrigin.host) says"
        alert.informativeText = message
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        if canCancel { alert.addButton(withTitle: "Cancel") }
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }
}
