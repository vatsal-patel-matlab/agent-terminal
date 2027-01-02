import AgentCore
import AppKit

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
    case starting
    case worktree

    var color: NSColor {
        guard case .status(let status) = self else { return Theme.mutedText }
        return StatusMark(status)?.color ?? Theme.mutedText
    }

    var word: String {
        switch self {
        case .later: return "Waiting to start"
        case .stopped: return "Stopped"
        case .starting: return "Starting"
        case .worktree: return "No agent"
        case .status(let status): return status == .done ? DashboardModel.finishedTitle : status.displayText ?? "No agent"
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
    var worktree: String?
    var mark: DashboardMark
    var name: String
    var project: String
    var nowLine: String
    var nowTone: DashboardNowTone
    var pulse: [PulseSlot]
    var waitLine: String?
    var metaLine: String
    var timeText: String
    var selected: Bool
    /// Its last turn ended by itself and nothing runs now, also after the user looked at it.
    var isFinished: Bool
    var context: ContextUsage?

    /// The activity of the last minutes. A finished agent and a task have nothing that moves.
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
    var context: ContextUsage?
    var request: HeldRequest?
    var healthNote: String?
    /// Only for an agent that stopped at the usage limit.
    var limit: LimitContinue.State?
    var controls: DashboardControls
    /// Other agents that work in the same project folder.
    var neighbours: [String] = []
    /// Its folder in Git. Nil outside Git, and until Git has answered.
    var worktree: WorktreeRowModel?
    /// False for a worktree in which no agent works.
    var hasConversation = true
    /// Only for a task without an agent.
    var task: DashboardTaskNote?
    var queue: [DeskMessage] = []
    /// Why the queue does not go on.
    var queueNote: String?

    var hasNotices: Bool { request != nil || healthNote != nil || !queue.isEmpty }
}

enum DeskPage: Hashable {
    /// The terminal in which Claude runs, or the text of a waiting task.
    case conversation
    case changes
    /// The same browser for every agent. Only when the user turned it on.
    case browser
}

struct DashboardActions {
    var select: (String) -> Void = { _ in }
    /// Selects it and puts the cursor in its terminal.
    var open: (String) -> Void = { _ in }
    var enterTerminal: () -> Void = {}
    var group: (DashboardGrouping) -> Void = { _ in }
    var newTask: () -> Void = {}
    var allow: () -> Void = {}
    var deny: () -> Void = {}
    var sendDeny: () -> Void = {}
    var sendAnswer: () -> Void = {}
    var press: (DashboardAction) -> Void = { _ in }
    var runTry: () -> Void = {}
    var removeMessage: (UUID) -> Void = { _ in }
    var sendAgain: () -> Void = {}
    var pauseQueue: () -> Void = {}
    var resumeQueue: () -> Void = {}
    var clearFinished: () -> Void = {}
    /// Asks first. Any agent of the list, not only the chosen one.
    var closeAgent: (UUID) -> Void = { _ in }
    var stopGroup: (String) -> Void = { _ in }
    var continueWaiting: () -> Void = {}
    var showPage: (DeskPage) -> Void = { _ in }
    /// True to continue after the limit resets, false to cancel that.
    var continueAtReset: (Bool) -> Void = { _ in }
    var nextStep: () -> Void = {}
}

/// UI-only dashboard state. The controller fills every field; views never talk to AgentStore.
@MainActor
final class DashboardModelView: ObservableObject {
    @Published var grouping: DashboardGrouping = .status
    @Published var density = Density.current
    /// For the buttons that name their keys.
    @Published var shortcuts = ShortcutRules(changed: [:])
    @Published var sections: [DashboardSection] = []
    @Published var summary = DashboardSummary(needsYouCount: 0, working: 0, waiting: 0, finished: 0)
    @Published var detail: DashboardDetail?
    @Published var limits: [AccountLimitsRow] = []
    @Published var empty = true
    @Published var continueBanner = false
    @Published var continueCount = 0
    @Published var pointerOverList = false
    @Published var denying = false
    @Published var denyReason = ""
    @Published var allowLocked = false
    /// What the user chose last. It stays when another agent is chosen.
    @Published var page: DeskPage = .conversation
    @Published var showsBrowser = false
    @Published var showsTryIt = false
    @Published var tryCommand = ""
    /// Counts up each time the page opens, so the list gets the keyboard.
    @Published var timesShown = 0
    /// Question form state. QuestionDetailView binds to this.
    let inbox = InboxModel()

    var rows: [DashboardRow] {
        sections.flatMap(\.rows)
    }

    var selectedRow: DashboardRow? {
        rows.first(where: \.selected)
    }

    /// What the chosen row can show: no changes outside Git, no conversation without an agent.
    /// The browser belongs to no agent, so it is always there.
    var shownPage: DeskPage {
        guard let detail else { return .conversation }
        if page == .browser, showsBrowser { return .browser }
        if !detail.hasConversation { return .changes }
        return detail.worktree == nil || page == .browser ? .conversation : page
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
