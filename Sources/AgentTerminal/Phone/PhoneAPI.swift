import AgentCore
import Foundation

/// Turns a request of a paired phone into one call on `PhoneSessions`. The server has checked the key before.
struct PhoneAPI {
    let sessions: PhoneSessions

    init(sessions: PhoneSessions) {
        self.sessions = sessions
    }

    @MainActor
    func handle(_ request: PhoneRequest) async -> PhoneResponse {
        let path = request.path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard path.count >= 3, path[0].isEmpty, path[1] == "api" else { return Self.notFound }
        let rest = Array(path.dropFirst(2))
        switch request.method {
        case "GET":
            return await read(rest)
        case "POST":
            guard Self.isJSON(request) else { return .problem(415, "Send JSON.") }
            guard let fields = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] else { return Self.badRequest }
            return await change(rest, fields)
        default:
            return Self.notFound
        }
    }

    // MARK: Reading

    @MainActor
    private func read(_ path: [String]) async -> PhoneResponse {
        if path == ["state"] { return .json(stateJSON()) }
        guard let (session, action) = target(path) else { return Self.notFound }
        switch action {
        case nil:
            let files = await sessions.files(of: session)
            // Git takes a moment. Show what is true now.
            guard let now = sessions.session(session.id) else { return Self.notFound }
            return .json(detailJSON(now, files: files))
        case "pr":
            return Self.answer(await sessions.previewPullRequest(session.id)) { Self.previewJSON($0) }
        default:
            return Self.notFound
        }
    }

    // MARK: Changing

    @MainActor
    private func change(_ path: [String], _ fields: [String: Any]) async -> PhoneResponse {
        if path == ["start"] { return await start(fields) }
        guard let (session, action) = target(path) else { return Self.notFound }
        switch action {
        case "prompt":
            guard let text = fields["text"] as? String else { return Self.badRequest }
            return Self.done(sessions.prompt(session.id, text))
        case "stop":
            return Self.done(sessions.stop(session.id))
        case "answer":
            guard let request = (fields["request"] as? String).flatMap(UUID.init(uuidString:)),
                  let decision = Self.decision(fields)
            else { return Self.badRequest }
            return Self.done(sessions.answer(session.id, request: request, decision))
        case "pr":
            guard let stamp = fields["stamp"] as? String, let title = fields["title"] as? String,
                  let text = fields["text"] as? String
            else { return Self.badRequest }
            return Self.answer(await sessions.makePullRequest(session.id, stamp: stamp, title: title, text: text)) { ["url": $0] }
        default:
            return Self.notFound
        }
    }

    @MainActor
    private func start(_ fields: [String: Any]) async -> PhoneResponse {
        guard let id = fields["project"] as? String, let task = fields["task"] as? String else { return Self.badRequest }
        guard let project = sessions.projects.first(where: { Self.projectID($0) == id }) else {
            return .problem(404, "This project is not on the list on the Mac.")
        }
        return Self.answer(await sessions.start(project: project, task: task)) { ["id": $0.uuidString] }
    }

    // MARK: Parts

    /// `session/<id>` or `session/<id>/<action>`.
    @MainActor
    private func target(_ path: [String]) -> (session: PhoneSessions.Session, action: String?)? {
        guard path.first == "session", (2 ... 3).contains(path.count),
              let session = UUID(uuidString: path[1]).flatMap(sessions.session)
        else { return nil }
        return (session, path.count == 3 ? path[2] : nil)
    }

    private static func decision(_ fields: [String: Any]) -> RequestController.Decision? {
        switch fields["decision"] as? String {
        case "allow":
            return .allow
        case "deny":
            return .deny(fields["reason"] as? String ?? "")
        case "answer":
            guard let list = fields["choices"] as? [[String: Any]] else { return nil }
            let choices = list.compactMap(choice)
            return choices.count == list.count ? .answer(choices) : nil
        default:
            return nil
        }
    }

    private static func choice(_ fields: [String: Any]) -> QuestionForm.Choice? {
        guard let picked = fields["picked"] as? [Int] else { return nil }
        let other = fields["other"]
        guard other == nil || other is NSNull || other is String else { return nil }
        return QuestionForm.Choice(picked: Set(picked), other: other as? String)
    }

    private static func isJSON(_ request: PhoneRequest) -> Bool {
        let type = request.headers["content-type"]?.split(separator: ";").first
        return type?.trimmingCharacters(in: .whitespaces).lowercased() == "application/json"
    }

    private static let notFound = PhoneResponse.problem(404, "This session or page is gone.")
    private static let badRequest = PhoneResponse.problem(400, "The Mac did not understand this.")

    private static func done(_ problem: String?) -> PhoneResponse {
        problem.map { PhoneResponse.problem(409, $0) } ?? PhoneResponse.json(["ok": true])
    }

    private static func answer<Value>(_ result: Result<Value, PhoneProblem>, _ show: (Value) -> [String: Any]) -> PhoneResponse {
        switch result {
        case .success(let value): return .json(show(value))
        case .failure(let problem): return .problem(409, problem.text)
        }
    }
}
