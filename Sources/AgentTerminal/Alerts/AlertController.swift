import AgentCore
import AppKit
import UserNotifications

/// Shows and removes the one Mac notification of each pane, and reports clicks.
@MainActor
final class AlertController: NSObject {
    private static let doneSound = UNNotificationSoundName("Glass.aiff")
    private static let needsYouSound = UNNotificationSoundName("Funk.aiff")
    static let allowAction = "allow"
    static let denyAction = "deny"
    static let reviewAction = "review"
    static let answerAction = "answer"
    static let replyAction = "reply"

    private let center: UNUserNotificationCenter
    private let isOnScreen: (PaneID) -> Bool
    private let placeOf: (PaneID) -> String
    private let heldOf: (PaneID) -> HeldRequest?
    private let onOpen: (PaneID?) -> Void
    private let onReview: (HeldRequest.ID) -> Void
    private let onAnswer: (HeldRequest.ID, RequestController.Decision) -> RequestController.AnswerResult
    private let onReply: (PaneID, String) -> Void
    private let log: AlertHistoryStore
    /// The newest alert of each pane. Showing takes a moment, and it may be out of date by then.
    private var current: [PaneID: UUID] = [:]

    /// Fails without an app bundle, where macOS notifications would crash.
    init?(
        log: AlertHistoryStore,
        isOnScreen: @escaping (PaneID) -> Bool,
        placeOf: @escaping (PaneID) -> String,
        heldOf: @escaping (PaneID) -> HeldRequest?,
        onOpen: @escaping (PaneID?) -> Void,
        onReview: @escaping (HeldRequest.ID) -> Void,
        onAnswer: @escaping (HeldRequest.ID, RequestController.Decision) -> RequestController.AnswerResult,
        onReply: @escaping (PaneID, String) -> Void
    ) {
        guard Bundle.main.bundleIdentifier != nil else {
            Log.alerts.info("alerts off: no app bundle")
            return nil
        }
        center = .current()
        self.log = log
        self.isOnScreen = isOnScreen
        self.placeOf = placeOf
        self.heldOf = heldOf
        self.onOpen = onOpen
        self.onReview = onReview
        self.onAnswer = onAnswer
        self.onReply = onReply
        super.init()
        center.delegate = self
        registerCategories()
        removeAll()
    }

    func handle(_ change: StatusChange) {
        switch AlertRule.decide(change, isOnScreen: isOnScreen(change.pane)) {
        case .show(let sound):
            show(change, sound: sound, title: nil)
        case .remove:
            remove([change.pane])
        }
    }

    func showQueuePaused(pane: PaneID, reason: String) {
        show(
            StatusChange(pane: pane, from: .working, to: .ready, text: reason),
            sound: .needsYou,
            title: QueueAlert.pausedTitle, kind: .queuePaused
        )
    }

    /// A health note is only a hint: one silent banner, never a sound.
    func showHealth(pane: PaneID, text: String) {
        let content = UNMutableNotificationContent()
        content.title = placeOf(pane)
        content.body = text
        let entry = record(pane: pane, kind: .health, text: text)
        content.userInfo = ["pane": pane.rawValue.uuidString, "request": ""]
        let request = UNNotificationRequest(
            identifier: "health-\(pane.rawValue.uuidString)", content: content, trigger: nil
        )
        Task { [weak self] in
            guard let self else { return }
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized else { return noteNotShown(entry) }
            do {
                try await center.add(request)
            } catch {
                noteNotShown(entry)
                Log.alerts.error("health note failed pane=\(pane, privacy: .public) code=\((error as NSError).code)")
            }
        }
    }

    /// After an answer, show the next held request of that pane without a sound.
    func showNext(in pane: PaneID, status: AgentStatus, text: String?) {
        guard !isOnScreen(pane), status.isWaitingOrAsking else { return }
        show(StatusChange(pane: pane, from: .working, to: status, text: text), sound: nil, title: nil)
    }

    func remove(_ panes: [PaneID]) {
        panes.forEach { current[$0] = nil }
        let ids = panes.map(\.rawValue.uuidString)
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Pane ids are new at each start, so alerts from an earlier run can never match.
    func removeAll() {
        current = [:]
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    /// Every alert that is raised, also when macOS may not show it.
    private func record(pane: PaneID, kind: AlertHistory.Kind, text: String) -> UUID {
        let request = kind == .permission || kind == .question ? heldOf(pane)?.id : nil
        let entry = AlertHistory.Entry(
            date: Date(), pane: pane, place: placeOf(pane), kind: kind, text: text, request: request
        )
        log.history.add(entry)
        return entry.id
    }

    private func noteNotShown(_ entry: UUID) {
        log.history.markNotShown(entry)
    }

    private func registerCategories() {
        let allow = UNNotificationAction(
            identifier: Self.allowAction, title: "Allow", options: [.authenticationRequired]
        )
        let deny = UNNotificationAction(
            identifier: Self.denyAction, title: "Deny", options: [.authenticationRequired, .destructive]
        )
        let review = UNNotificationAction(identifier: Self.reviewAction, title: "Review", options: [.foreground])
        let answer = UNNotificationAction(identifier: Self.answerAction, title: "Answer", options: [.foreground])
        let reply = UNTextInputNotificationAction(
            identifier: Self.replyAction, title: "Reply", options: [.authenticationRequired],
            textInputButtonTitle: "Send", textInputPlaceholder: "Next prompt"
        )
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "allow", actions: [allow, deny], intentIdentifiers: []),
            UNNotificationCategory(identifier: "review", actions: [review, deny], intentIdentifiers: []),
            UNNotificationCategory(identifier: "answer", actions: [answer], intentIdentifiers: []),
            UNNotificationCategory(identifier: "reply", actions: [reply], intentIdentifiers: []),
        ])
    }

    private func show(_ change: StatusChange, sound: AlertSound?, title: String?, kind: AlertHistory.Kind? = nil) {
        let pane = change.pane
        let content = UNMutableNotificationContent()
        content.title = title ?? AlertText.title(for: change.to) ?? ""
        content.subtitle = placeOf(pane)
        content.body = change.text ?? AlertText.fallbackBody(for: change.to)
        if let sound {
            content.sound = UNNotificationSound(named: sound == .finished ? Self.doneSound : Self.needsYouSound)
        }
        content.userInfo = [
            "pane": pane.rawValue.uuidString,
            "request": heldOf(pane)?.id.uuidString ?? "",
        ]
        let request = UNNotificationRequest(identifier: pane.rawValue.uuidString, content: content, trigger: nil)
        // The same id, so an alert that was not shown is noted at its entry.
        let alert = (kind ?? AlertHistory.Kind(change.to)).map { record(pane: pane, kind: $0, text: content.body) } ?? UUID()
        current[pane] = alert
        Task { [weak self] in
            await self?.deliver(request, alert: alert, pane: pane, status: change.to, body: content.body)
        }
    }

    private func deliver(
        _ request: UNNotificationRequest, alert: UUID, pane: PaneID, status: AgentStatus, body: String
    ) async {
        let settings = await center.notificationSettings()
        guard current[pane] == alert else { return noteNotShown(alert) }
        guard settings.authorizationStatus == .authorized else {
            noteNotShown(alert)
            Log.alerts.info("alert skipped pane=\(pane, privacy: .public) reason=not allowed")
            return
        }
        let held = heldOf(pane)
        let kind = AlertButtons.kind(
            status: status, held: held, alertBody: body,
            previewsHidden: settings.showPreviewsSetting == .never
        )
        let content = request.content.mutableCopy() as? UNMutableNotificationContent ?? UNMutableNotificationContent()
        content.categoryIdentifier = category(for: kind)
        let updated = UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil)
        do {
            try await center.add(updated)
            Log.alerts.info("alert shown pane=\(pane, privacy: .public) status=\(status.logName, privacy: .public)")
        } catch {
            noteNotShown(alert)
            Log.alerts.error("alert failed pane=\(pane, privacy: .public) code=\((error as NSError).code)")
        }
        if current[pane] == nil {
            remove([pane])
        }
    }

    private func category(for kind: AlertButtons.Kind) -> String {
        switch kind {
        case .allowDeny: return "allow"
        case .review: return "review"
        case .answer: return "answer"
        case .reply: return "reply"
        case .none: return ""
        }
    }
}

extension AlertController: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let info = response.notification.request.content.userInfo
        let pane = (info["pane"] as? String).flatMap(PaneID.init(uuidString:))
        let request = (info["request"] as? String).flatMap(UUID.init(uuidString:))
        let replyText = (response as? UNTextInputNotificationResponse)?.userText
        DispatchQueue.main.async { [weak self] in
            self?.handleAction(action, pane: pane, request: request, replyText: replyText)
            completionHandler()
        }
    }

    private func handleAction(_ action: String, pane: PaneID?, request: UUID?, replyText: String?) {
        switch action {
        case UNNotificationDefaultActionIdentifier:
            Log.alerts.info("alert clicked")
            onOpen(pane)
        case Self.allowAction:
            if let request { _ = onAnswer(request, .allow) } else { onOpen(pane) }
        case Self.denyAction:
            if let request { _ = onAnswer(request, .deny("")) } else { onOpen(pane) }
        case Self.reviewAction, Self.answerAction:
            if let request { onReview(request) } else { onOpen(pane) }
        case Self.replyAction:
            if let pane, let replyText { onReply(pane, replyText) }
        default:
            break
        }
    }
}
