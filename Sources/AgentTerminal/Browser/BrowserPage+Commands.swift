import AgentCore
import AppKit
import WebKit

/// What Claude can do in the browser.
extension BrowserPage {
    /// Shorter than the command line waits for an answer.
    private static let longestLoad: TimeInterval = 30
    private static let pollInterval: Duration = .milliseconds(100)
    /// A click can start to open a page a moment later.
    private static let settleTime: Duration = .milliseconds(200)

    /// `help` needs no page, so the workspace answers it.
    func run(_ command: BrowserCommand) async -> Result<String, BrowserCommand.Problem> {
        isUsedByClaude = true
        defer { isUsedByClaude = false }
        do {
            return .success(try await text(for: command))
        } catch let problem as BrowserCommand.Problem {
            return .failure(problem)
        } catch {
            let script = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
            return .failure(.init(script ?? error.localizedDescription))
        }
    }

    private func text(for command: BrowserCommand) async throws -> String {
        switch command {
        case .open(let url):
            open(url)
            return try await loadedPage()
        case .back:
            guard webView.canGoBack else { throw BrowserCommand.Problem("There is no page to go back to.") }
            webView.goBack()
            return try await loadedPage()
        case .reload:
            reload()
            return try await loadedPage()
        case .read:
            if let loadProblem { throw BrowserCommand.Problem(loadProblem) }
            return try await script(BrowserScript.read)
        case .click(let target):
            return try await act(BrowserScript.click, ["target": target])
        case .fill(let target, let text):
            return try await act(BrowserScript.fill, ["target": target, "text": text])
        case .press(let key):
            return try await act(BrowserScript.press, ["key": key])
        case .wait(let text, let seconds):
            return try await wait(for: text, seconds: seconds)
        case .evaluate(let code):
            return try await script(BrowserScript.evaluate(BrowserCommand.functionBody(for: code)), in: .page)
        case .screenshot:
            return try await screenshot()
        case .console:
            return console.isEmpty ? "(nothing)" : console.joined(separator: "\n")
        case .help:
            return ""
        }
    }

    private func script(
        _ body: String, _ arguments: [String: Any] = [:], in world: WKContentWorld? = nil
    ) async throws -> String {
        let value = try await webView.callAsyncJavaScript(
            body, arguments: arguments, in: nil, contentWorld: world ?? .defaultClient
        )
        return value as? String ?? ""
    }

    private func act(_ body: String, _ arguments: [String: Any]) async throws -> String {
        let before = webView.url
        let done = try await script(body, arguments)
        try await Task.sleep(for: Self.settleTime)
        guard webView.isLoading || webView.url != before || loadProblem != nil else { return done }
        return "\(done)\n\(try await loadedPage())"
    }

    private func loadedPage() async throws -> String {
        let end = Date().addingTimeInterval(Self.longestLoad)
        while webView.isLoading, Date() < end { try await Task.sleep(for: Self.pollInterval) }
        if let loadProblem { throw BrowserCommand.Problem(loadProblem) }
        var lines = [webView.title ?? "", webView.url?.absoluteString ?? ""].filter { !$0.isEmpty }
        if let httpStatus, httpStatus >= 400 { lines.append("HTTP \(httpStatus)") }
        if webView.isLoading { lines.append("Still loading.") }
        return lines.joined(separator: "\n")
    }

    private func wait(for text: String, seconds: Double) async throws -> String {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            // While a new page opens there is nothing to ask, so an error only means "not yet".
            let shown = try? await webView.callAsyncJavaScript(
                BrowserScript.shows, arguments: ["text": text], in: nil, contentWorld: .defaultClient
            )
            if shown as? Bool == true { return "The page shows it." }
            try await Task.sleep(for: Self.pollInterval)
        } while Date() < end
        throw BrowserCommand.Problem("The page did not show this text in time.")
    }

    /// The app chooses the path, so this can never replace a file of the user.
    private func screenshot() async throws -> String {
        if let loadProblem { throw BrowserCommand.Problem(loadProblem) }
        let image = try await webView.takeSnapshot(configuration: nil)
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              let png = bitmap.representation(using: .png, properties: [:])
        else { throw BrowserCommand.Problem("The picture could not be made.") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agent-terminal-browser")
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let file = folder.appendingPathComponent("\(UUID().uuidString.prefix(8)).png")
        try png.write(to: file)
        return file.path
    }
}
