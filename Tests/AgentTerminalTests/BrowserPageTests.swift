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
private func openPage(_ html: String = page) async throws -> BrowserPage {
    let pane = BrowserPage(store: .nonPersistent())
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
private func failure(_ pane: BrowserPage, _ command: BrowserCommand) async -> String? {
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
    let pane = BrowserPage(store: .nonPersistent())
    defer { pane.close() }
    let url = try #require(URL(string: "http://127.0.0.1:\(port)/"))
    #expect(await failure(pane, .open(url)) != nil)
    #expect(await failure(pane, .read) != nil)
}

/// A window with one terminal, without a real shell.
@MainActor
private final class Practice {
    let home: PracticeHome
    let settings: BrowserSettings
    let workspace: WorkspaceController
    let session: TerminalPaneSession
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1200, height: 700), styleMask: [.titled], backing: .buffered, defer: false
    )
    private var answers: [String] = []
    var terminal: PaneID { session.paneID }

    init() throws {
        home = try PracticeHome()
        settings = home.browserSettings
        workspace = WorkspaceController(
            store: AgentStore(), socketPath: nil, accounts: home.accounts, browserSettings: settings
        )
        window.isReleasedWhenClosed = false
        workspace.attach(to: window)
        session = TerminalPaneSession(paneID: workspace.model.focusedPane, startDirectory: "/tmp", socketPath: nil)
        workspace.sessions[session.paneID] = session
        workspace.refreshUI()
    }

    /// Without this, a test would use the browser data of the user.
    func usePrivateBrowser() {
        workspace.browser = BrowserPage(store: .nonPersistent())
    }

    func send(_ words: String..., from pane: PaneID? = nil) async throws -> String {
        let count = answers.count
        workspace.handleBrowserRequest(
            paneIDText: (pane ?? terminal).rawValue.uuidString, body: Data(words.map { "\($0)\0" }.joined().utf8),
            reply: HookReply { self.answers.append(String(decoding: $0, as: UTF8.self)) }
        )
        try await until { self.answers.count > count }
        return answers.last ?? ""
    }
}

@MainActor
@Test func theBrowserIsOffUntilTheUserTurnsItOn() async throws {
    let practice = try Practice()
    #expect(!practice.settings.isOn && !practice.settings.allowsClaude)
    var openedSettings = 0
    practice.workspace.showSettings = { openedSettings += 1 }
    practice.workspace.toggleBrowser()
    #expect(openedSettings == 1)
    #expect(!practice.workspace.gitPanelVisible && practice.workspace.browser == nil)
    #expect(try await practice.send("open", "localhost:3000").hasPrefix("error\n"))

    practice.settings.allowsClaude = true
    #expect(!practice.settings.claudeMayUse, "Nothing works while the browser is off")
    practice.settings.allowsClaude = false
    practice.settings.isOn = true
    #expect(try await practice.send("open", "localhost:3000").hasPrefix("error\n"), "The user can have it without Claude")
    #expect(practice.workspace.browser == nil)
    #expect(practice.home.browserSettings.isOn, "It is kept for the next start")
}

@MainActor
@Test func theButtonOpensAndClosesTheBrowserOnTheRight() throws {
    let practice = try Practice()
    practice.settings.isOn = true
    practice.usePrivateBrowser()
    let browser = try #require(practice.workspace.browser)
    practice.workspace.toggleBrowser()
    practice.window.layoutIfNeeded()
    #expect(practice.workspace.gitPanel.page == .browser)
    #expect(browser.view.window === practice.window && browser.webView.frame.height > 300)
    #expect((practice.window.firstResponder as? NSView)?.isDescendant(of: browser.view) == true)
    practice.workspace.toggleBrowser()
    #expect(!practice.workspace.gitPanelVisible)
    #expect(practice.window.firstResponder === practice.session.terminalView)

    practice.workspace.toggleBrowser()
    practice.settings.isOn = false
    #expect(!practice.workspace.gitPanelVisible && practice.workspace.browser == nil)
    #expect(practice.workspace.gitPanel.page == .review)
}

@MainActor
@Test func claudeOpensItWithoutTakingTheKeyboardAndOneAgentAtATime() async throws {
    let practice = try Practice()
    practice.settings.isOn = true
    practice.settings.allowsClaude = true
    practice.usePrivateBrowser()
    let other = TerminalPaneSession(paneID: PaneID(), startDirectory: "/tmp", socketPath: nil)
    practice.workspace.sessions[other.paneID] = other
    #expect(try await practice.send("open", "http://127.0.0.1:59999/").hasPrefix("error\n"))
    #expect(practice.workspace.gitPanelVisible && practice.workspace.gitPanel.page == .browser)
    #expect(practice.window.firstResponder === practice.session.terminalView)
    #expect(practice.workspace.model.tabs == [practice.terminal], "It is not a tab")

    #expect(try await practice.send("eval", "1", from: other.paneID).contains("Another agent"))
    #expect(try await practice.send("eval", "1", from: PaneID()).contains("closed"))
    practice.workspace.endSession(practice.terminal)
    #expect(try await practice.send("eval", "1", from: other.paneID) == "ok\n1")
}

@MainActor
@Test func claudeLeavesAnOpenPanelAlone() async throws {
    let practice = try Practice()
    practice.settings.isOn = true
    practice.settings.allowsClaude = true
    practice.usePrivateBrowser()
    practice.workspace.showGitPanel(page: .worktrees)
    _ = try await practice.send("open", "http://127.0.0.1:59999/")
    #expect(practice.workspace.gitPanel.page == .worktrees)
}

/// The usual order: open the page, see that the server is off, start it, reload.
@MainActor
@Test func reloadTriesAFailedPageAgain() async throws {
    let pane = BrowserPage(store: .nonPersistent())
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

/// On the Agents page the browser is a tab beside Changes, and it is the same page for every agent.
@MainActor
@Test func theAgentsPageShowsTheSameBrowser() async throws {
    let page = try await PracticePage()
    let first = try await page.addAgent("first", in: page.repo.main)
    let second = try await page.addAgent("second", in: page.repo.main)
    page.dashboard.select(first.rawValue.uuidString)
    page.dashboard.show(page: .browser)
    #expect(page.dashboard.model.shownPage == .conversation, "It is off")

    page.workspace.connectBrowser()
    page.workspace.refreshDashboard = { [weak dashboard = page.dashboard] in dashboard?.reload() }
    page.workspace.browserSettings.isOn = true
    let browser = BrowserPage(store: .nonPersistent())
    page.workspace.browser = browser
    page.workspace.toggleBrowser()
    #expect(page.dashboard.model.shownPage == .browser)
    #expect(browser.view.superview === page.dashboard.browserBox)
    page.dashboard.select(second.rawValue.uuidString)
    #expect(page.dashboard.model.shownPage == .browser)
    #expect(page.workspace.browser === browser)

    // A question is never answered from here.
    try page.send("PermissionRequest", to: second, ["tool_name": "Bash", "tool_input": ["command": "rm -rf build"]])
    page.dashboard.allow()
    #expect(page.requests.requests.count == 1)

    page.workspace.toggleBrowser()
    #expect(page.dashboard.model.shownPage == .conversation)
    page.workspace.toggleBrowser()
    page.workspace.browserSettings.isOn = false
    #expect(page.dashboard.model.shownPage == .conversation && page.workspace.browser == nil)
}
