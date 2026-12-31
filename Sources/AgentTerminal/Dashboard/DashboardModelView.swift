import AgentCore
import Foundation

enum DashboardNowTone: Equatable {
    case normal
    case permission
    case failed
    case done
}

enum PulseSlot: Equatable {
    case nothing
    case read
    case run
    case edit
    case waiting
    case failed
}

enum DashboardMark: Equatable {
    case status(AgentStatus)
    case later
    case stopped

    var word: String {
        switch self {
        case .later: return "Waiting to start"
        case .stopped: return "Stopped"
        case .status(let status): return status.displayText ?? "No agent"
        }
    }
}

struct DashboardSummary: Equatable {
    var needsYouCount: Int
    var working: Int
    var waiting: Int
    var finished: Int
}

struct DashboardRow: Equatable, Identifiable {
    var id: String
    var pane: UUID?
    var task: UUID?
    var mark: DashboardMark
    var name: String
    var project: String
    var nowLine: String
    var nowTone: DashboardNowTone
    var pulse: [PulseSlot]
    var waitLine: String?
    var timeText: String
    var selected: Bool

    /// A finished agent and a task have nothing that moves.
    var showsPulse: Bool {
        guard case .status(let status) = mark else { return false }
        return status.isMidTurn || status == .failed
    }
}

struct DashboardSection: Equatable, Identifiable {
    var id: String
    var title: String
    var countText: String
    var rows: [DashboardRow]
}

/// One line of work inside a turn.
struct DeskStep: Equatable, Identifiable {
    var id: UUID
    var kind: PulseSlot
    var text: String
    var duration: String
    var indent: Int
    var children: [DeskStep]
}

struct DeskTurn: Equatable, Identifiable {
    struct StateLine: Equatable {
        var text: String
        var isFailure: Bool
    }

    var id: UUID
    var timeText: String
    var prompt: String?
    var bars: [PulseSlot]
    var steps: [DeskStep]
    var workText: String
    /// What it does now, or why it ended without an answer.
    var stateLine: StateLine?
    var reply: String?
}

struct DeskMessage: Equatable, Identifiable {
    var id: UUID
    var text: String
    var isSending: Bool
    var maybeSent: Bool
}

struct DashboardTaskNote: Equatable {
    var text: String
    var reason: String
}

struct DashboardDetail: Equatable {
    var id: String
    var name: String
    var mark: DashboardMark
    var meta: String
    var folder: String
    var request: HeldRequest?
    var healthNote: String?
    var controls: DashboardControls
    /// Only for a task without an agent.
    var task: DashboardTaskNote?
    var turns: [DeskTurn] = []
    var delivery: MessageDelivery?
    var queue: [DeskMessage] = []
    /// Why the queue does not go on.
    var queueNote: String?
}

struct DashboardActions {
    var select: (String) -> Void = { _ in }
    var open: (String) -> Void = { _ in }
    var group: (DashboardGrouping) -> Void = { _ in }
    var newTask: () -> Void = {}
    var allow: () -> Void = {}
    var deny: () -> Void = {}
    var sendDeny: () -> Void = {}
    var sendAnswer: () -> Void = {}
    var press: (DashboardAction) -> Void = { _ in }
    var runTry: () -> Void = {}
    var sendMessage: () -> Void = {}
    var removeMessage: (UUID) -> Void = { _ in }
    var sendAgain: () -> Void = {}
    var pauseQueue: () -> Void = {}
    var resumeQueue: () -> Void = {}
    var clearFinished: () -> Void = {}
    var stopGroup: (String) -> Void = { _ in }
    var continueWaiting: () -> Void = {}
}

/// UI-only dashboard state. The controller fills every field; views never talk to AgentStore.
@MainActor
final class DashboardModelView: ObservableObject {
    @Published var grouping: DashboardGrouping = .status
    @Published var sections: [DashboardSection] = []
    @Published var summary = DashboardSummary(needsYouCount: 0, working: 0, waiting: 0, finished: 0)
    @Published var detail: DashboardDetail?
    @Published var empty = true
    @Published var continueBanner = false
    @Published var continueCount = 0
    @Published var pointerOverList = false
    @Published var denying = false
    @Published var denyReason = ""
    @Published var allowLocked = false
    /// Unsent messages, by row.
    @Published var drafts: [String: String] = [:]
    @Published var messageProblem: String?
    @Published var showsTryIt = false
    @Published var tryCommand = ""
    /// Counts up each time the page opens, so the list gets the keyboard.
    @Published var timesShown = 0
    /// The cursor is in the message field.
    var isWriting = false
    /// Question form state. QuestionDetailView binds to this.
    let inbox = InboxModel()

    var rows: [DashboardRow] {
        sections.flatMap(\.rows)
    }

    var selectedRow: DashboardRow? {
        rows.first(where: \.selected)
    }

    func syncInbox() {
        inbox.denying = denying
        inbox.denyReason = denyReason
        inbox.allowLocked = allowLocked
        if let request = detail?.request {
            inbox.held = [request]
            inbox.selected = .held(request.id)
            inbox.placeOf = { [weak self] _ in self?.detail?.name ?? "" }
        } else {
            inbox.held = []
            inbox.selected = nil
        }
    }
}
