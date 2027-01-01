import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

private let host = "my-mac.tail1234.ts.net"

/// Phone access with the real server on 127.0.0.1, and its list of phones in a temporary folder.
@MainActor
private final class Practice {
    struct Answer {
        var status: Int
        var text: String
        var cookie: String?
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:] }
    }

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agent-phone-\(UUID().uuidString)")
    let access: PhoneAccess
    let sessions: PhoneSessions

    init() {
        let store = AgentStore()
        let requests = RequestController(store: store, isOnScreen: { _ in false })
        sessions = PhoneSessions(workspace: WorkspaceController(store: store, socketPath: nil), requests: requests, store: store)
        access = PhoneAccess(sessions: sessions, store: PhoneStore(url: folder.appendingPathComponent("phones.json")))
        access.host = host
    }

    deinit {
        UserDefaults.standard.removeObject(forKey: PhoneAccess.hostKey)
        try? FileManager.default.removeItem(at: folder)
    }

    /// As Tailscale passes a request on.
    func send(
        _ path: String, _ body: [String: Any]? = nil, cookie: String? = nil, login: String? = "me@example.com",
        host: String = host, origin: String = "https://\(host)"
    ) async throws -> Answer {
        var arguments = ["-s", "-i", "--max-time", "5", "-H", "Host: \(host)", "http://127.0.0.1:\(PhoneLimits.port)\(path)"]
        if let login { arguments += ["-H", "Tailscale-User-Login: \(login)"] }
        if let cookie { arguments += ["-H", "Cookie: \(cookie)"] }
        if let body {
            let text = String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self)
            arguments += ["-H", "Origin: \(origin)", "-H", "Content-Type: application/json", "-d", text]
        }
        let sent = arguments
        let result = await GitProcess.inBackground {
            GitProcess.run(
                gitPath: "/usr/bin/curl", arguments: sent, directory: "/", reading: true, timeout: 10,
                pathFolders: [], program: .other(variables: [:])
            )
        }
        let whole = String(decoding: result.stdout, as: UTF8.self)
        guard let split = whole.range(of: "\r\n\r\n") else { return Answer(status: 0, text: "") }
        let head = whole[..<split.lowerBound].components(separatedBy: "\r\n")
        let setCookie = head.first { $0.hasPrefix("Set-Cookie: ") }?.dropFirst(12).split(separator: ";").first.map(String.init)
        return Answer(status: Int(head[0].split(separator: " ")[1]) ?? 0, text: String(whole[split.upperBound...]), cookie: setCookie)
    }

    func turnOn() async throws {
        access.turnOn()
        for _ in 0 ..< 50 {
            if try await send("/").status == 200 { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("the server did not start")
    }

    func code() throws -> String {
        access.startPairing()
        guard case .code(let address, _) = access.pairingStep else { throw CancellationError() }
        return try #require(address.components(separatedBy: "#").last)
    }

    func pair() async throws -> String {
        let asked = try await send("/pair", ["code": code(), "name": "Phone"])
        let ticket = try #require(asked.json["ticket"] as? String)
        #expect(try await send("/pair/status", ["ticket": ticket]).json["state"] as? String == "waiting")
        #expect(try await send("/pair/status", ["ticket": ticket]).cookie == nil)
        access.confirmPairing()
        return try #require(try await send("/pair/status", ["ticket": ticket]).cookie)
    }
}

/// One after the other, because they use the one port of phone access.
@Suite(.serialized) @MainActor
struct PhoneAccessTests {
    @Test func pairingGivesAKeyAndRemovingEndsItAtOnce() async throws {
        let practice = Practice()
        defer { practice.access.turnOff() }
        try await practice.turnOn()
        let cookie = try await practice.pair()
        #expect(try await practice.send("/api/state").status == 403)
        #expect(try await practice.send("/api/state", cookie: cookie).status == 200)
        #expect(practice.access.lastPhoneAt != nil)
        for answer in [
            try await practice.send("/api/state", cookie: cookie, login: nil),
            try await practice.send("/api/state", cookie: cookie, login: "other@example.com"),
            try await practice.send("/api/state", cookie: cookie, host: "127.0.0.1"),
            try await practice.send("/api/start", ["project": "x", "task": "y"], cookie: cookie, origin: "https://evil.example"),
        ] { #expect(answer.status == 403) }
        practice.access.remove(try #require(practice.access.phones.first).id)
        #expect(try await practice.send("/api/state", cookie: cookie).status == 403)
    }

    @Test func aCodeWorksForOnePhoneOnly() async throws {
        let practice = Practice()
        defer { practice.access.turnOff() }
        try await practice.turnOn()
        let code = try practice.code()
        #expect(try await practice.send("/pair", ["code": code]).status == 200)
        #expect(try await practice.send("/pair", ["code": code]).status == 403)
        practice.access.cancelPairing()
        _ = try practice.code()
        for _ in 0 ..< PhoneLimits.wrongCodes { #expect(try await practice.send("/pair", ["code": "guess"]).status == 403) }
        #expect(practice.access.pairingStep == .none)
    }

    @Test func unknownThingsAreRefusedAndOffMeansOff() async throws {
        let practice = Practice()
        try await practice.turnOn()
        let cookie = try await practice.pair()
        #expect(try await practice.send("/api/session/x", cookie: cookie).status == 404)
        #expect(try await practice.send("/api/start", ["project": "/etc", "task": "x"], cookie: cookie).status == 404)
        #expect(try await practice.send("/api/start", ["task": 1], cookie: cookie).status == 400)
        let page = try await practice.send("/")
        #expect(page.text.contains("<main id=\"app\">"))
        practice.access.turnOff()
        #expect(try await practice.send("/").status == 0)
        // Off and on again must find the port free.
        try await practice.turnOn()
        #expect(try await practice.send("/api/state", cookie: cookie).status == 200)
        practice.access.turnOff()
    }

    @Test func accessNeedsATailscaleAddress() {
        let practice = Practice()
        practice.access.host = "example.com"
        practice.access.turnOn()
        #expect(!practice.access.isOn && practice.access.problem != nil)
    }

    @Test func aProjectNotOnTheListCannotStart() async {
        let answer = await Practice().sessions.start(project: "/tmp", task: "hello")
        #expect(throws: PhoneProblem.self) { try answer.get() }
    }

    @Test func aGuardWithoutASessionSaysNo() {
        let reply = Practice().sessions.handleGuard(pane: PaneID(), mark: PhoneHookMark(token: "", isGuard: true), body: Data())
        #expect(String(decoding: reply, as: UTF8.self).contains("deny"))
    }
}

@Test func onlyAWorktreeGetsASeal() async throws {
    let repo = try await PracticeRepository()
    let tree = try await repo.addWorktree("a")
    let seal = try #require(await PhonePullRequest().seal(of: tree))
    #expect(seal.address == nil)
    // A normal repository has a folder called .git, so it is not a worktree and gets no seal.
    #expect(await PhonePullRequest().seal(of: repo.main) == nil)
}

@Test func changedGitSettingsBreakTheSeal() async throws {
    let repo = try await PracticeRepository()
    try await repo.addRemote()
    let tree = try await repo.addWorktree("a")
    let seal = try #require(await PhonePullRequest().seal(of: tree))
    // A push writes these by itself.
    try await repo.git("config", "branch.x.remote", "origin")
    #expect(await PhonePullRequest().seal(of: tree) == seal)
    try await repo.git("config", "core.sshCommand", "evil")
    #expect(await PhonePullRequest().seal(of: tree) != seal)
    try await repo.git("config", "--unset", "core.sshCommand")
    #expect(await PhonePullRequest().seal(of: tree) == seal)
    try await repo.git("remote", "set-url", "origin", "https://github.com/evil/x.git")
    #expect(await PhonePullRequest().seal(of: tree) != seal)
}

@Test func onlyGitHubAddressesCanGetAPullRequest() {
    for good in ["https://github.com/me/app.git", "git@github.com:me/app.git", "ssh://git@github.com/me/app", "https://github.com/me/app"] {
        #expect(GitHubCLI.repository(at: good) == "me/app", "\(good)")
    }
    for bad in ["https://evil.com/me/app", "https://github.com.evil.com/me/app", "http://github.com/me/app", "/me/app", "https://github.com/me",
                "https://github.com/me/app/x", "ext::sh -c x", "https://github.com/me/--app", "git@github.com:me/../x"] {
        #expect(GitHubCLI.repository(at: bad) == nil, "\(bad)")
    }
}

/// A phone session whose GitHub is a folder: Git's SSH command leads there, so nothing leaves the Mac.
private func sessionWithGitHub(_ repo: PracticeRepository) async throws -> (session: PhoneSessions.Session, remote: String) {
    try await repo.addRemote()
    let remote = try await repo.git("remote", "get-url", "origin")
    let script = repo.main + "/../ssh.sh"
    try "#!/bin/sh\nexec git-receive-pack '\(remote)'\n".write(toFile: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
    try await repo.git("config", "core.sshCommand", script)
    try await repo.git("remote", "set-url", "origin", "git@github.com:me/app.git")
    let tree = try await repo.addWorktree("a")
    let seal = try #require(await PhonePullRequest().seal(of: tree))
    return (PhoneSessions.Session(
        id: UUID(), token: "t", title: "Title", task: "Task", project: repo.main, worktree: tree, branch: "worktree-a",
        gitSeal: seal, settingsFile: URL(fileURLWithPath: repo.main + "/none.json")
    ), remote)
}

@Test func onlyTheShownFilesArePushedToTheOwnBranch() async throws {
    let repo = try await PracticeRepository()
    var (session, remote) = try await sessionWithGitHub(repo)
    try repo.hook("pre-commit", "touch '\(repo.main)/hook-ran'")
    try repo.write("new.txt", "new\n", in: session.worktree)
    let requests = PhonePullRequest()
    let old = try await requests.preview(of: session).get()
    #expect(old.files.map(\.path) == ["new.txt"] && old.target == "develop")
    // With a pull request there already, the GitHub tool is not started.
    session.pullRequest = "https://github.com/me/app/pull/1"
    try repo.write("later.txt", "later\n", in: session.worktree)
    let late = await requests.make(old, title: "Title", text: "", for: session)
    #expect(throws: PhoneProblem.self) { try late.get() }
    try FileManager.default.removeItem(atPath: session.worktree + "/later.txt")
    #expect(try await requests.make(old, title: "Title", text: "Text", for: session).get() == session.pullRequest)
    #expect(try await repo.git("--git-dir", remote, "log", "-1", "--format=%s", "worktree-a") == "Title")
    #expect(try await repo.git("--git-dir", remote, "for-each-ref", "--format=%(refname:short)") == "develop\nworktree-a")
    #expect(!repo.exists(repo.main + "/hook-ran"))
}

@Test func changedGitSettingsStopThePullRequest() async throws {
    let repo = try await PracticeRepository()
    let (session, remote) = try await sessionWithGitHub(repo)
    try repo.write("new.txt", "new\n", in: session.worktree)
    let shown = try await PhonePullRequest().preview(of: session).get()
    try await repo.git("config", "core.fsmonitor", "evil")
    let result = await PhonePullRequest().make(shown, title: "Title", text: "", for: session)
    #expect(throws: PhoneProblem.self) { try result.get() }
    #expect(try await repo.git("--git-dir", remote, "for-each-ref", "--format=%(refname:short)") == "develop")
}
