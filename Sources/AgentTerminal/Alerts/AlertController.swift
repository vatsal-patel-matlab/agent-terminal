import AgentCore
import AppKit
import UserNotifications

/// Shows and removes the one Mac notification of each pane, and reports clicks.
@MainActor
final class AlertController: NSObject {
    private static let doneSound = UNNotificationSoundName("Glass.aiff")
    private static let needsYouSound = UNNotificationSoundName("Funk.aiff")

    private let center: UNUserNotificationCenter
    private let isOnScreen: (PaneID) -> Bool
    private let placeOf: (PaneID) -> String
    private let onOpen: (PaneID?) -> Void
    /// The newest alert of each pane. Showing takes a moment, and it may be out of date by then.
    private var current: [PaneID: UUID] = [:]

    /// Fails without an app bundle, where macOS notifications would crash.
    init?(
        isOnScreen: @escaping (PaneID) -> Bool,
        placeOf: @escaping (PaneID) -> String,
        onOpen: @escaping (PaneID?) -> Void
    ) {
        guard Bundle.main.bundleIdentifier != nil else {
            Log.alerts.info("alerts off: no app bundle")
            return nil
        }
        center = .current()
        self.isOnScreen = isOnScreen
        self.placeOf = placeOf
        self.onOpen = onOpen
        super.init()
        center.delegate = self
        removeAll()
    }

    func handle(_ change: StatusChange) {
        switch AlertRule.decide(change, isOnScreen: isOnScreen(change.pane)) {
        case .show(let sound):
            show(change, sound: sound)
        case .remove:
            remove([change.pane])
        }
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

    private func show(_ change: StatusChange, sound: AlertSound) {
        let pane = change.pane
        let content = UNMutableNotificationContent()
        content.title = AlertText.title(for: change.to) ?? ""
        content.subtitle = placeOf(pane)
        content.body = change.text ?? AlertText.fallbackBody(for: change.to)
        content.sound = UNNotificationSound(named: sound == .finished ? Self.doneSound : Self.needsYouSound)
        let request = UNNotificationRequest(identifier: pane.rawValue.uuidString, content: content, trigger: nil)
        let alert = UUID()
        current[pane] = alert
        Task { [weak self] in
            await self?.deliver(request, alert: alert, pane: pane, status: change.to)
        }
    }

    private func deliver(_ request: UNNotificationRequest, alert: UUID, pane: PaneID, status: AgentStatus) async {
        // macOS gives no error when notifications are off, so ask first.
        let settings = await center.notificationSettings()
        guard current[pane] == alert else { return }
        guard settings.authorizationStatus == .authorized else {
            Log.alerts.info("alert skipped pane=\(pane, privacy: .public) reason=not allowed")
            return
        }
        do {
            try await center.add(request)
            Log.alerts.info("alert shown pane=\(pane, privacy: .public) status=\(status.logName, privacy: .public)")
        } catch {
            Log.alerts.error("alert failed pane=\(pane, privacy: .public) code=\((error as NSError).code)")
        }
        // Answered while it was being added. A newer alert has the same id and replaces this one.
        if current[pane] == nil {
            remove([pane])
        }
    }
}

extension AlertController: UNUserNotificationCenterDelegate {
    /// Without this, macOS shows nothing while the app is in front, for example on another tab.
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
        let isClick = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        let id = response.notification.request.identifier
        DispatchQueue.main.async { [weak self] in
            if isClick {
                Log.alerts.info("alert clicked")
                self?.onOpen(PaneID(uuidString: id))
            }
            completionHandler()
        }
    }
}
