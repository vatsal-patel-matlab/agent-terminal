import Foundation

/// The queued prompts of one pane, and what the app should do next.
public struct PromptQueue: Equatable, Sendable {
    public static let sendDelay: TimeInterval = 1
    public static let confirmLimit: TimeInterval = 5

    public enum State: Equatable, Sendable {
        case waiting
        case sending
        case paused(String)
    }

    public enum Decision: Equatable, Sendable {
        case none
        case send(String)
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public let id: UUID
        public var text: String
        public var maybeSent: Bool

        public init(id: UUID = UUID(), text: String, maybeSent: Bool = false) {
            self.id = id
            self.text = text
            self.maybeSent = maybeSent
        }
    }

    public private(set) var items: [Item] = []
    public private(set) var state: State?
    public private(set) var showsSendNow = false
    private var sendAfter: Date?
    private var confirmBy: Date?
    private var sentText: String?
    private var lastMessage: String?
    /// The user had paused the queue before writing a message that goes out first.
    private var pausesAfterMessage = false

    public init() {}

    public var isPaused: Bool {
        if case .paused = state { return true }
        return false
    }

    public var pauseReason: String? {
        if case .paused(let reason) = state { return reason }
        return nil
    }

    public var canResume: Bool {
        isPaused && items.first?.maybeSent != true
    }

    @discardableResult
    public mutating func add(_ text: String, claudeReady: Bool) -> QueueText.Problem? {
        if let problem = QueueText.problem(adding: text, count: items.count) { return problem }
        let wasEmpty = items.isEmpty
        items.append(Item(text: text.trimmingCharacters(in: .whitespacesAndNewlines)))
        if state == nil { state = .waiting }
        if wasEmpty, claudeReady, state == .waiting {
            showsSendNow = true
        }
        return nil
    }

    /// A message for Claude. When Claude is ready it goes out now, before the queued prompts.
    public mutating func say(
        _ text: String, situation: PromptRule.Situation, now: Date
    ) -> (problem: QueueText.Problem?, decision: Decision) {
        let isReady = MessageDelivery(status: situation.status) == .now
        if let problem = add(text, claudeReady: isReady) { return (problem, .none) }
        // A prompt that may have arrived stays first, or it could be sent twice.
        guard isReady, state != .sending, !items.contains(where: \.maybeSent) else { return (nil, .none) }
        items.insert(items.removeLast(), at: 0)
        pausesAfterMessage = pauseReason == Self.pausedByYou && items.count > 1
        state = .waiting
        return (nil, sendNow(situation: situation, now: now))
    }

    public mutating func edit(_ id: UUID, text: String) -> QueueText.Problem? {
        guard let index = items.firstIndex(where: { $0.id == id }), canChange(index) else { return nil }
        if let problem = QueueText.problem(adding: text, count: 0) { return problem }
        items[index].text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return nil
    }

    public mutating func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), canChange(index) else { return }
        items.remove(at: index)
        if items.isEmpty { clear() }
        else if items[0].maybeSent == false, case .paused = state, pauseReason == Self.unconfirmed {
            state = .waiting
        }
    }

    public mutating func move(_ id: UUID, by offset: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }), canChange(index) else { return }
        let target = index + offset
        guard items.indices.contains(target), canChange(target) else { return }
        items.swapAt(index, target)
    }

    public mutating func pauseByUser() {
        guard !items.isEmpty else { return }
        pause(Self.pausedByYou)
    }

    public mutating func resume(now: Date, readyToSend: Bool) {
        guard canResume else { return }
        state = .waiting
        showsSendNow = false
        sendAfter = readyToSend ? now.addingTimeInterval(Self.sendDelay) : nil
    }

    /// The paste did not go out. Keep the prompt and pause; never try again by itself.
    public mutating func sendFailed() {
        guard state == .sending else { return }
        sentText = nil
        confirmBy = nil
        pause(Self.notReady)
    }

    /// The user asked to send the first prompt now, while Claude is already Ready.
    public mutating func sendNow(situation: PromptRule.Situation, now: Date) -> Decision {
        showsSendNow = false
        return sendFirst(situation: situation, now: now)
    }

    public mutating func sendAgain(situation: PromptRule.Situation, now: Date) -> Decision {
        guard items.first?.maybeSent == true else { return .none }
        items[0].maybeSent = false
        state = .waiting
        return sendFirst(situation: situation, now: now)
    }

    public mutating func apply(_ event: HookEvent, now: Date) {
        guard event.isMainAgent else { return }
        switch event.kind {
        case .stop(false):
            lastMessage = event.lastMessage
            if state == .waiting, !items.isEmpty {
                sendAfter = now.addingTimeInterval(Self.sendDelay)
            }
        case .stop(true):
            break
        case .userPromptSubmit:
            sendAfter = nil
            confirm(event.promptText)
        case .interrupt:
            pause(Self.stoppedByYou)
        case .stopFailure:
            pause(Self.stoppedWithError)
        case .sessionEnd:
            pause(Self.claudeClosed)
        default:
            break
        }
    }

    public mutating func sessionTakenOver() {
        pause(Self.claudeClosed)
    }

    /// Call with the current time. Sends after the 1 second wait, or pauses after 5 seconds.
    public mutating func advance(now: Date, situation: PromptRule.Situation) -> Decision {
        if state == .sending, let confirmBy, now >= confirmBy {
            items[0].maybeSent = true
            pause(Self.unconfirmed)
            return .none
        }
        guard state == .waiting, let sendAfter, now >= sendAfter else { return .none }
        self.sendAfter = nil
        if QueueText.endsWithQuestion(lastMessage) {
            pause(Self.askedSomething)
            return .none
        }
        return sendFirst(situation: situation, now: now)
    }

    public static let unconfirmed = "Not sure this arrived. Check the tab."
    public static let stoppedByYou = "You stopped Claude"
    public static let stoppedWithError = "Claude stopped with an error"
    public static let claudeClosed = "Claude was closed"
    public static let unsentText = "You have unsent text in this tab"
    public static let notReady = "Claude is not ready for a prompt"
    public static let askedSomething = "Claude asked you something"
    public static let pausedByYou = "Paused by you"

    private mutating func sendFirst(situation: PromptRule.Situation, now: Date) -> Decision {
        guard state == .waiting, let first = items.first else { return .none }
        if situation.hasUnsentText {
            pause(Self.unsentText)
            return .none
        }
        guard PromptRule.maySend(first.text, in: situation) else {
            pause(Self.notReady)
            return .none
        }
        state = .sending
        sentText = first.text
        confirmBy = now.addingTimeInterval(Self.confirmLimit)
        showsSendNow = false
        return .send(first.text)
    }

    private mutating func confirm(_ prompt: String?) {
        guard let sentText, QueueText.matches(sentText, eventPrompt: prompt) else { return }
        let goOn = !isPaused || pauseReason == Self.unconfirmed
        items.removeFirst()
        self.sentText = nil
        confirmBy = nil
        sendAfter = nil
        let staysPaused = pausesAfterMessage
        pausesAfterMessage = false
        if items.isEmpty {
            clear()
        } else if staysPaused {
            pause(Self.pausedByYou)
        } else if goOn {
            state = .waiting
        }
    }

    private mutating func pause(_ reason: String) {
        guard !items.isEmpty else { return }
        state = .paused(reason)
        sendAfter = nil
        showsSendNow = false
    }

    private func canChange(_ index: Int) -> Bool {
        !(state == .sending && index == 0)
    }

    private mutating func clear() {
        items = []
        state = nil
        showsSendNow = false
        sendAfter = nil
        confirmBy = nil
        sentText = nil
        lastMessage = nil
        pausesAfterMessage = false
    }
}
