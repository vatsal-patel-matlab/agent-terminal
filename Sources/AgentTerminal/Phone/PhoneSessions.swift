import AgentCore
import Foundation
import SwiftTerm

struct PhoneProblem: Error, Equatable {
    let text: String

    static let gitDidNotAnswer = PhoneProblem(text: "Git did not answer. Try again.")
}

/// The sessions a phone may use, and everything it may do with them. Any doubt means no.
@MainActor
final class PhoneSessions: ObservableObject {
    struct Session: Identifiable, Sendable {
        let id: UUID
        /// Its hooks send this, so another Claude in the same tab is not taken for it.
        let token: String
        let title: String
        let task: String
        let project: String
        let worktree: String
        let branch: String
        let gitSeal: PhonePullRequest.Seal
        let settingsFile: URL
        var pane: PaneID?
        /// The Claude we started, as the child of the tab's shell.
        var pids: Set<pid_t> = []
        /// What the hooks said last. `PhoneSessions.isRunning` also looks at the process.
        var isLive = false
        var transcript = PhoneTranscript()
        var pullRequest: String?
    }

    static let notRunning = "Claude is not running in this session now."
    private static let changedRequest = "This was already answered or it changed. Look again."
    private static let unknownSession = "This session is gone."
    private static let projectsKey = "phoneProjects"
    /// Claude gets this long to end before its settings file goes.
    private static let endSeconds: TimeInterval = 5

    @Published private(set) var sessions: [Session] = []
    @Published private(set) var projects: [String]
    let workspace: WorkspaceController
    let requests: RequestController
    let store: AgentStore
    let pullRequests = PhonePullRequest()
    /// What each phone screen showed last, with the files that would go in.
    var previews: [UUID: PhonePullRequest.Preview] = [:]
    /// Sessions whose pull request is being made now.
    var sending: Set<UUID> = []
    private var allowLock = AllowLock()

    init(workspace: WorkspaceController, requests: RequestController, store: AgentStore) {
        self.workspace = workspace
        self.requests = requests
        self.store = store
        projects = UserDefaults.standard.stringArray(forKey: Self.projectsKey) ?? []
    }

    // MARK: Projects

    /// Only the main folder of a repository, so the phone never works inside the worktree of another agent.
    func addProject(_ path: String) async -> String? {
        let runner = GitRunner.shared
        guard let folder = Self.realPath(path),
              let top = await runner.line(["rev-parse", "--show-toplevel"], in: folder), Self.realPath(top) == folder,
              let main = await runner.worktrees(in: folder)?.first?.path, Self.realPath(main) == folder
        else { return "Choose the main folder of a Git project." }
        guard await runner.head(in: folder) != nil else { return "Make a first commit in this project, then add it." }
        guard !projects.contains(folder) else { return nil }
        saveProjects(projects + [folder])
        return nil
    }

    func removeProject(_ path: String) {
        saveProjects(projects.filter { $0 != path })
    }

    private func saveProjects(_ list: [String]) {
        projects = list
        UserDefaults.standard.set(list, forKey: Self.projectsKey)
    }

    /// Git gives real paths, so ours must be real too.
    private static func realPath(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    // MARK: Hooks

    func handleGuard(pane: PaneID?, mark: PhoneHookMark, body: Data) -> Data {
        guard let pane, let session = session(in: pane), PhoneSecret.same(mark.token, session.token) else {
            Log.phone.error("tool call denied reason=unknown session")
            return PhoneGuard.reply("Agent Terminal does not know this phone session.")
        }
        let denial = PhoneGuard.denial(body: body, worktree: session.worktree)
        if denial != nil { Log.phone.info("pane=\(pane, privacy: .public) tool call denied") }
        return PhoneGuard.reply(denial)
    }

    /// For every event that the pane's agent took. One without our token comes from a Claude without our limits.
    func note(pane: PaneID, event: HookEvent, mark: PhoneHookMark?) {
        guard let session = session(in: pane) else { return }
        guard let mark, PhoneSecret.same(mark.token, session.token) else {
            update(session.id) { $0.isLive = false }
            Log.phone.info("pane=\(pane, privacy: .public) phone session lost reason=another agent")
            return
        }
        switch event.kind {
        case .sessionStart where event.isMainAgent:
            let running = foregroundPrograms(in: pane)
            update(session.id) {
                // Also after /clear it is the same program. Another one, even with our settings, was not started by us.
                if $0.pids.isEmpty { $0.pids = running }
                $0.isLive = !$0.pids.isDisjoint(with: running)
            }
        case .sessionEnd where event.isMainAgent:
            update(session.id) { $0.isLive = false }
        default:
            guard session.isLive else { return }
        }
        update(session.id) { $0.transcript.apply(event, at: Date()) }
    }

    func paneClosed(_ pane: PaneID) {
        guard let session = session(in: pane) else { return }
        update(session.id) {
            $0.isLive = false
            $0.pane = nil
        }
        Task {
            try? await Task.sleep(for: .seconds(Self.endSeconds))
            removeSettings(of: session)
        }
    }

    func quit() {
        for session in sessions {
            update(session.id) { $0.isLive = false }
            removeSettings(of: session)
        }
    }

    private func removeSettings(of session: Session) {
        guard GitPaths.exists(session.settingsFile.path) else { return }
        do {
            try FileManager.default.removeItem(at: session.settingsFile)
        } catch {
            Log.phone.error("settings file of a phone session stays")
        }
    }

    // MARK: State

    func session(_ id: UUID) -> Session? {
        sessions.first { $0.id == id }
    }

    private func session(in pane: PaneID) -> Session? {
        sessions.first { $0.pane == pane }
    }

    func isPhonePane(_ pane: PaneID) -> Bool {
        session(in: pane).map(isRunning) ?? false
    }

    /// Our Claude still runs and has the keyboard. After Control-Z the shell would run a prompt as a command.
    func isRunning(_ session: Session) -> Bool {
        guard session.isLive, let pane = session.pane else { return false }
        return !session.pids.isDisjoint(with: foregroundPrograms(in: pane))
    }

    private func foregroundPrograms(in pane: PaneID) -> Set<pid_t> {
        guard let tab = workspace.sessions[pane] else { return [] }
        return ProcessInspection.foregroundChildren(of: tab.terminalView.process.shellPid)
    }

    func add(_ session: Session) {
        sessions.append(session)
    }

    func update(_ id: UUID, _ change: (inout Session) -> Void) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        change(&sessions[index])
    }

    // MARK: What the phone does

    func prompt(_ id: UUID, _ text: String) -> String? {
        guard let session = session(id) else { return Self.unknownSession }
        guard let pane = session.pane, isRunning(session) else { return Self.notRunning }
        guard !sending.contains(id) else { return "The pull request is being made. Wait until it is done." }
        if let problem = PhonePrompt.problem(text) { return problem }
        if let reason = PromptRule.reason(text, in: workspace.promptSituation(of: pane)) { return reason }
        return workspace.trySendPrompt(text, to: pane) ? nil : PromptProblem.notReady
    }

    /// The same as Esc in the tab.
    func stop(_ id: UUID) -> String? {
        guard let session = session(id) else { return Self.unknownSession }
        guard let pane = session.pane, isRunning(session), let tab = workspace.sessions[pane] else { return Self.notRunning }
        guard store.status(of: pane).isMidTurn else { return "Claude is not working now." }
        tab.terminalView.send(data: [0x1b][...])
        store.handleKey(.escape, pane: pane)
        Log.phone.info("pane=\(pane, privacy: .public) stopped from the phone")
        return nil
    }

    func answer(_ id: UUID, request requestID: UUID, _ decision: RequestController.Decision) -> String? {
        guard let session = session(id) else { return Self.unknownSession }
        guard let pane = session.pane, isRunning(session) else { return Self.notRunning }
        guard let request = requests.request(requestID), request.pane == pane else { return Self.changedRequest }
        switch (request.content, decision) {
        case (.tool(let tool), .allow):
            guard tool.canAllow else { return "Answer on the Mac. The phone cannot show all of this request." }
            guard !allowLock.isLocked(at: Date()) else { return "Wait a moment, then look at this request again." }
        case (.tool, .deny):
            break
        case (.question(let form), .answer(let choices)):
            guard form.answeredInput(choices) != nil else { return "Answer every question first." }
        default:
            return Self.changedRequest
        }
        guard requests.answer(requestID, decision) == .sent else { return Self.changedRequest }
        allowLock.lock(at: Date())
        return nil
    }
}
