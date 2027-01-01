import Foundation

/// Every alert of this run. Its texts can contain commands and messages, so it is never written or logged.
public struct AlertHistory: Equatable, Sendable {
    public enum Kind: CaseIterable, Sendable {
        case permission, question, done, failed, queuePaused, health

        /// Nil for a status that never raises an alert.
        public init?(_ status: AgentStatus) {
            switch status {
            case .waitingPermission: self = .permission
            case .askingQuestion: self = .question
            case .done: self = .done
            case .failed: self = .failed
            case .noAgent, .ready, .working: return nil
            }
        }

        public var title: String {
            switch self {
            case .permission: return AlertText.title(for: .waitingPermission) ?? ""
            case .question: return AlertText.title(for: .askingQuestion) ?? ""
            case .done: return AlertText.title(for: .done) ?? ""
            case .failed: return AlertText.title(for: .failed) ?? ""
            case .queuePaused: return QueueAlert.pausedTitle
            case .health: return "Claude may need a look"
            }
        }
    }

    public struct Entry: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let date: Date
        public let pane: PaneID
        /// The project and the tab, as they were then.
        public let place: String
        public let kind: Kind
        public let text: String
        /// The request it is about, if the app holds one.
        public let request: UUID?
        /// False when macOS did not show it, such as when notifications are off.
        public internal(set) var wasShown = true

        public init(
            id: UUID = UUID(), date: Date, pane: PaneID, place: String, kind: Kind, text: String, request: UUID? = nil
        ) {
            self.id = id
            self.date = date
            self.pane = pane
            self.place = place
            self.kind = kind
            self.text = text
            self.request = request
        }
    }

    public static let limit = 500

    /// Newest first.
    public private(set) var entries: [Entry] = []

    public init() {}

    /// The alert of a waiting request is raised again after other events. It stays one entry.
    public mutating func add(_ entry: Entry) {
        if let request = entry.request, entries.contains(where: { $0.request == request }) { return }
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    public mutating func markNotShown(_ id: Entry.ID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].wasShown = false
    }

    public mutating func clear() {
        entries = []
    }

    public func matching(_ search: String) -> [Entry] {
        let words = SearchWords(search)
        return entries.filter { words.match([$0.place, $0.kind.title, $0.text]) }
    }
}
