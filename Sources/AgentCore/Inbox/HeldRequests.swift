import Foundation

/// One request that waits for the user's answer in the app.
public struct HeldRequest: Equatable, Sendable, Identifiable {
    public enum Content: Equatable, Sendable {
        case tool(ToolRequest)
        case question(QuestionForm)
    }

    public let id: UUID
    public let pane: PaneID
    public let sessionID: String
    public let agentID: String?
    public let arrivedAt: Date
    public let content: Content

    public init(
        id: UUID = UUID(), pane: PaneID, sessionID: String, agentID: String?, arrivedAt: Date, content: Content
    ) {
        self.id = id
        self.pane = pane
        self.sessionID = sessionID
        self.agentID = agentID
        self.arrivedAt = arrivedAt
        self.content = content
    }
}

/// All held requests. Taking one also removes it, so a request can never be answered twice.
public struct HeldRequests: Equatable, Sendable {
    /// Against a broken program that asks without end.
    public static let limit = 50

    /// The longest wait first.
    public private(set) var list: [HeldRequest] = []

    public init() {}

    public mutating func add(_ request: HeldRequest) {
        list.append(request)
    }

    public mutating func take(_ id: HeldRequest.ID) -> HeldRequest? {
        list.firstIndex { $0.id == id }.map { list.remove(at: $0) }
    }

    public mutating func takeAll(in pane: PaneID) -> [HeldRequest] {
        take { $0.pane == pane }
    }

    /// Requests that Claude no longer waits for. Call it only with events the pane accepted.
    public mutating func takeEnded(by event: HookEvent, in pane: PaneID) -> [HeldRequest] {
        take { $0.pane == pane && Self.ends($0, event) }
    }

    private static func ends(_ request: HeldRequest, _ event: HookEvent) -> Bool {
        if request.sessionID != event.sessionID { return true }
        guard event.isMainAgent else { return false }
        switch event.kind {
        case .sessionEnd:
            return true
        case .userPromptSubmit, .stop, .stopFailure, .interrupt:
            return request.agentID == nil
        default:
            // Also a finished tool ends nothing: another one may have run at the same time.
            return false
        }
    }

    private mutating func take(where shouldTake: (HeldRequest) -> Bool) -> [HeldRequest] {
        let taken = list.filter(shouldTake)
        list.removeAll(where: shouldTake)
        return taken
    }
}
