import AgentCore
import Foundation

/// What the phone page gets to see. Every text from Claude shows its hidden characters.
extension PhoneAPI {
    private static let shownSteps = 50

    /// Not the path, which is nobody's business, and not the place in the list, which moves when one is removed.
    static func projectID(_ path: String) -> String {
        String(PhoneSecret.hash(path).prefix(16))
    }

    @MainActor
    func stateJSON() -> [String: Any] {
        let projects = sessions.projects
        return [
            "sessions": sessions.sessions.reversed().map(sessionJSON),
            "projects": projects.map { ["id": Self.projectID($0), "name": ProjectName.shown($0, among: projects)] },
        ]
    }

    @MainActor
    private func sessionJSON(_ session: PhoneSessions.Session) -> [String: Any] {
        let isRunning = sessions.isRunning(session)
        let status = isRunning ? session.pane.map(sessions.store.status) ?? .noAgent : .noAgent
        let isStarting = !isRunning && session.pids.isEmpty && session.pane != nil
        return [
            "id": session.id.uuidString,
            "title": VisibleText.show(session.title),
            "project": ProjectName.shown(session.project, among: sessions.projects),
            "branch": session.branch,
            "status": Self.word(for: status),
            "statusText": status.displayText ?? (isStarting ? "Starting. If this takes long, look at the Mac." : "Not running"),
            "live": isRunning,
            "needsYou": status.isWaitingOrAsking,
        ]
    }

    @MainActor
    func detailJSON(_ session: PhoneSessions.Session, files: [PhonePullRequest.File]) -> [String: Any] {
        var result = sessionJSON(session)
        result["chat"] = session.transcript.items.map {
            ["id": $0.id, "role": $0.role.rawValue, "text": VisibleText.show($0.text)]
        }
        result["steps"] = sessions.steps(of: session, limit: Self.shownSteps).map {
            ["id": $0.id.uuidString, "kind": $0.kind.rawValue, "text": $0.text]
        }
        result["files"] = files.map(Self.fileJSON)
        result["pullRequest"] = Self.orNull(session.pullRequest)
        result["request"] = Self.orNull(requestJSON(session))
        return result
    }

    static func previewJSON(_ preview: PhonePullRequest.Preview) -> [String: Any] {
        [
            "files": preview.files.map(fileJSON), "branch": preview.branch, "target": preview.target,
            "title": preview.title, "text": preview.text, "stamp": preview.stamp,
        ]
    }

    private static func fileJSON(_ file: PhonePullRequest.File) -> [String: Any] {
        [
            "path": VisibleText.show(file.path), "change": file.change,
            "added": orNull(file.added), "removed": orNull(file.removed),
        ]
    }

    private static func orNull(_ value: Any?) -> Any {
        value ?? NSNull()
    }

    // MARK: Request

    /// The one that waits longest. Nil when Claude waits for nothing.
    @MainActor
    private func requestJSON(_ session: PhoneSessions.Session) -> [String: Any]? {
        guard let pane = session.pane, sessions.isRunning(session) else { return nil }
        guard let request = sessions.requests.oldest(in: pane) else {
            return sessions.store.status(of: pane).isWaitingOrAsking ? ["kind": "mac"] : nil
        }
        let id = request.id.uuidString
        switch request.content {
        case .tool(let tool):
            return [
                "kind": "tool", "id": id, "tool": tool.toolName, "folder": tool.folder ?? "", "canAllow": tool.canAllow,
                "parts": tool.parts.map(Self.partJSON),
            ]
        case .question(let form):
            return ["kind": "question", "id": id, "questions": form.questions.map(Self.questionJSON)]
        }
    }

    private static func partJSON(_ part: ToolRequest.Part) -> [String: Any] {
        switch part {
        case .command(let text): return ["kind": "command", "text": text]
        case .claudeSays(let text): return ["kind": "says", "text": text]
        case .path(let text): return ["kind": "path", "text": text]
        case .address(let text): return ["kind": "address", "text": text]
        case .removed(let text): return ["kind": "removed", "text": text]
        case .added(let text): return ["kind": "added", "text": text]
        case .otherFields(let text): return ["kind": "other", "text": text]
        }
    }

    private static func questionJSON(_ question: QuestionForm.Question) -> [String: Any] {
        [
            "text": VisibleText.show(question.text), "header": VisibleText.show(question.header ?? ""),
            "several": question.allowsSeveral,
            "options": question.options.map {
                ["label": VisibleText.show($0.label), "description": VisibleText.show($0.description ?? "")]
            },
        ]
    }

    private static func word(for status: AgentStatus) -> String {
        switch status {
        case .noAgent: return "none"
        case .ready: return "ready"
        case .working: return "working"
        case .waitingPermission: return "permission"
        case .askingQuestion: return "question"
        case .done: return "done"
        case .failed: return "failed"
        }
    }
}
