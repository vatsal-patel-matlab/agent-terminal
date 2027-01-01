import AgentCore
import AppKit
import Testing
@testable import AgentTerminal

private let page = """
<title>Shop</title><h1>Welcome</h1>
<label>Name <input id="name"></label><input id="secret" type="password" value="hunter2">
<select id="size"><option value="s">Small</option><option value="l">Large</option></select>
<button id="save" onclick="document.querySelector('#out').textContent = 'Saved ' + document.querySelector('#name').value">Save</button>
<button id="off" disabled>Off</button><button id="ask" onclick="this.textContent = String(confirm('Sure?'))">Ask</button>
<div style="position:relative"><button id="under">Under</button><div style="position:absolute;inset:0">cover</div></div>
<p id="out"></p>
<script>var secretOfPage = 42; console.warn('careful', {a: 1}); setTimeout(() => { throw new Error('broken') }, 0)</script>
"""

@MainActor
private func openPage(_ html: String = page) async throws -> BrowserPane {
    let pane = BrowserPane(paneID: PaneID(), origin: PaneID(), isForClaude: true)
    pane.webView.loadHTMLString(html, baseURL: URL(string: "http://localhost/"))
    try await until { !pane.webView.isLoading && pane.webView.title == "Shop" }
    return pane
}

@MainActor
private func until(_ isTrue: () -> Bool) async throws {
    for _ in 0 ..< 400 where !isTrue() { try await Task.sleep(for: .milliseconds(25)) }
    #expect(isTrue())
}

@MainActor
private func failure(_ pane: BrowserPane, _ command: BrowserCommand) async -> String? {
    if case .failure(let problem) = await pane.run(command) { return problem.text }
    return nil
}

@MainActor
@Test func claudeReadsFillsAndClicksAPage() async throws {
    let pane = try await openPage()
    defer { pane.close() }
    let text = try await pane.run(.read).get()
    #expect(text.contains("Welcome"))
    #expect(!text.contains("hunter2"))
    let save = try #require(text.split(separator: "\n").first { $0.contains("\"Save\"") }?.split(separator: " ").first)
    _ = try await pane.run(.fill("#name", text: "Ana \"B\" 🙂")).get()
    _ = try await pane.run(.fill("#size", text: "Large")).get()
    _ = try await pane.run(.click(String(save))).get()
    _ = try await pane.run(.wait("Saved Ana \"B\" 🙂", seconds: 5)).get()
    #expect(try await pane.run(.evaluate("document.querySelector('#size').value")).get() == "l")
}

@MainActor
@Test func aClickThatCannotWorkSaysWhy() async throws {
    let pane = try await openPage()
    defer { pane.close() }
    #expect(await failure(pane, .click("#off"))?.contains("disabled") == true)
    #expect(await failure(pane, .click("#under"))?.contains("covered") == true)
    #expect(await failure(pane, .click("#nothing")) != nil)
    #expect(await failure(pane, .click("e999")) != nil)
    #expect(await failure(pane, .fill("#size", text: "Huge"))?.contains("Small") == true)
    #expect(await failure(pane, .wait("never there", seconds: 0.2)) != nil)
}

@MainActor
@Test func scriptsSeeThePageAndReportErrors() async throws {
    let pane = try await openPage()
    defer { pane.close() }
    #expect(try await pane.run(.evaluate("secretOfPage")).get() == "42")
    #expect(try await pane.run(.evaluate("undefined")).get() == "undefined")
    #expect(try await pane.run(.evaluate("const a = await Promise.resolve([1]); return a[0]")).get() == "1")
    #expect(await failure(pane, .evaluate("nothingHere.x"))?.contains("nothingHere") == true)
    try await until { pane.console.contains { $0.contains("broken") } }
    #expect(pane.console.contains { $0.hasPrefix("warn: careful") })
}

@MainActor
@Test func aQuestionOfThePageIsNeverAccepted() async throws {
    let pane = try await openPage()
    defer { pane.close() }
    _ = try await pane.run(.click("#ask")).get()
    #expect(try await pane.run(.evaluate("document.querySelector('#ask').textContent")).get() == "false")
    #expect(pane.console.contains { $0.contains("Sure?") })
}

/// React keeps its own copy of a field's value and ignores text that was set through the page's own objects.
@MainActor
@Test func fillingAFieldIsNoticedByReact() async throws {
    let pane = try await openPage("""
    <title>Shop</title><input id="name"><script>
    const field = document.querySelector('#name');
    const real = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
    let known = '', changes = 0;
    Object.defineProperty(field, 'value', {
      configurable: true, get() { return real.get.call(this) }, set(v) { known = v; real.set.call(this, v) }
    });
    document.addEventListener('input', () => { if (field.value !== known) { known = field.value; changes++ } });
    </script>
    """)
    defer { pane.close() }
    _ = try await pane.run(.fill("#name", text: "Ana")).get()
    #expect(try await pane.run(.evaluate("changes + known")).get() == "1Ana")
}

@MainActor
@Test func enterSendsAForm() async throws {
    let pane = try await openPage("""
    <title>Shop</title><form onsubmit="event.preventDefault(); document.title = 'Sent'"><input id="name"></form>
    """)
    defer { pane.close() }
    _ = try await pane.run(.fill("#name", text: "Ana")).get()
    _ = try await pane.run(.press("Enter")).get()
    #expect(try await pane.run(.evaluate("document.title")).get() == "Sent")
}

@MainActor
@Test func aScreenshotIsAPicture() async throws {
    let pane = try await openPage()
    defer { pane.close() }
    let path = try await pane.run(.screenshot).get()
    defer { try? FileManager.default.removeItem(atPath: path) }
    #expect((NSImage(contentsOfFile: path)?.size.width ?? 0) > 100)
}

@MainActor
@Test(arguments: [59_999, 1]) func aServerThatIsNotThereIsAProblem(port: Int) async throws {
    let pane = BrowserPane(paneID: PaneID(), origin: PaneID(), isForClaude: true)
    defer { pane.close() }
    let url = try #require(URL(string: "http://127.0.0.1:\(port)/"))
    #expect(await failure(pane, .open(url)) != nil)
    #expect(await failure(pane, .read) != nil)
}

@MainActor
@Test func onlyTheUsersBrowserKeepsLogins() {
    for isForClaude in [true, false] {
        let pane = BrowserPane(paneID: PaneID(), origin: PaneID(), isForClaude: isForClaude)
        defer { pane.close() }
        #expect(pane.webView.configuration.websiteDataStore.isPersistent == !isForClaude)
    }
}

/// A terminal reaches only the browser it opened.
@MainActor
@Test func claudeCannotUseTheUsersBrowser() async throws {
    let workspace = WorkspaceController(store: AgentStore(), socketPath: nil, accounts: try PracticeHome().accounts)
    let terminal = workspace.model.focusedPane
    workspace.sessions[terminal] = TerminalPaneSession(paneID: terminal, startDirectory: "/tmp", socketPath: nil)
    workspace.newBrowser()
    #expect(workspace.browsers.count == 1)
    #expect(workspace.shellPane == terminal)
    var answers: [String] = []
    for pane in [terminal, PaneID()] {
        workspace.handleBrowserRequest(
            paneIDText: pane.rawValue.uuidString, body: Data("read\0".utf8),
            reply: HookReply { answers.append(String(decoding: $0, as: UTF8.self)) }
        )
    }
    try await until { answers.count == 2 }
    #expect(answers.allSatisfy { $0.hasPrefix("error\n") })
    let browser = try #require(workspace.browsers.keys.first)
    workspace.removePane(browser)
    #expect(workspace.browsers.isEmpty)
    #expect(workspace.model.tabs == [terminal])
}

/// Claude's browser opens beside its terminal, and what the user types still goes to the terminal.
@MainActor
@Test func claudesBrowserOpensAndClosesWithoutTakingTheKeyboard() async throws {
    let workspace = WorkspaceController(store: AgentStore(), socketPath: nil, accounts: try PracticeHome().accounts)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1200, height: 700), styleMask: [.titled], backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    workspace.attach(to: window)
    let terminal = workspace.model.focusedPane
    let session = TerminalPaneSession(paneID: terminal, startDirectory: "/tmp", socketPath: nil)
    workspace.sessions[terminal] = session
    workspace.refreshUI()
    #expect(window.firstResponder === session.terminalView)

    var answers: [String] = []
    func send(_ words: String...) async throws {
        let count = answers.count
        workspace.handleBrowserRequest(
            paneIDText: terminal.rawValue.uuidString, body: Data(words.map { "\($0)\0" }.joined().utf8),
            reply: HookReply { answers.append(String(decoding: $0, as: UTF8.self)) }
        )
        try await until { answers.count > count }
    }
    try await send("open", "http://127.0.0.1:59999/")
    let browser = try #require(workspace.browsers.values.first)
    #expect(workspace.model.tabs == [terminal, browser.paneID])
    #expect(workspace.model.focusedPane == terminal)
    #expect(window.firstResponder === session.terminalView)
    window.layoutIfNeeded()
    #expect(browser.view.window === window)
    #expect(browser.webView.frame.width > 300 && browser.webView.frame.height > 300)

    try await send("open", "http://127.0.0.1:59999/")
    #expect(workspace.browsers.count == 1)

    workspace.focusPane(browser.paneID)
    browser.view.focusAddress()
    try await Task.sleep(for: .milliseconds(50))
    #expect((window.firstResponder as? NSView)?.isDescendant(of: browser.view) == true)
    workspace.focusPane(terminal)
    #expect(window.firstResponder === session.terminalView)

    try await send("close")
    #expect(answers.last == "ok\nClosed.")
    #expect(workspace.browsers.isEmpty)
    #expect(workspace.model.tabs == [terminal])
    #expect(window.firstResponder === session.terminalView)
}

/// The usual order: open the page, see that the server is off, start it, reload.
@MainActor
@Test func reloadTriesAFailedPageAgain() async throws {
    let pane = BrowserPane(paneID: PaneID(), origin: PaneID(), isForClaude: true)
    defer { pane.close() }
    let port = 59_998
    let url = try #require(URL(string: "http://127.0.0.1:\(port)/"))
    #expect(await failure(pane, .open(url)) != nil)
    #expect(pane.view.addressText == url.absoluteString)
    #expect(await failure(pane, .reload) != nil)

    let server = Process()
    let answer = Pipe()
    server.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
    server.arguments = ["-l", "127.0.0.1", "\(port)"]
    server.standardInput = answer
    server.standardOutput = FileHandle.nullDevice
    try server.run()
    defer { server.terminate() }
    let html = "<title>Started</title>"
    answer.fileHandleForWriting.write(Data(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(html.count)\r\nConnection: close\r\n\r\n\(html)".utf8
    ))
    try await Task.sleep(for: .milliseconds(300))
    #expect(try await pane.run(.reload).get().contains("Started"))
}
