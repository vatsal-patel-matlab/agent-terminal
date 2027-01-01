import AgentCore
import AppKit
import UserNotifications

/// Asks macOS for permission to show notifications, or explains how to turn them on.
@MainActor
enum AlertPermission {
    /// Once Claude is connected. Says nothing if the user already decided.
    static func askIfUndecided() async {
        guard await status() == .notDetermined else { return }
        await ask()
    }

    static func presentFromMenu() async {
        switch await status() {
        case .none:
            break
        case .notDetermined:
            await ask()
        case .authorized:
            offerSettings(
                title: "Notifications are on",
                text: "You get a notification when Claude needs you or finishes and you cannot see its tab."
            )
        default:
            explainOff()
        }
    }

    private static func status() async -> UNAuthorizationStatus? {
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private static func ask() async {
        let alert = NSAlert()
        alert.messageText = "Get told when Claude needs you"
        alert.informativeText = """
        macOS shows a small message at the top right of your screen.
        Point at it, click Options, then Allow. It goes away after a few seconds.
        """
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Not Now")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        Log.alerts.info("notification permission granted=\(granted)")
        if !granted {
            explainOff()
        }
    }

    private static func explainOff() {
        offerSettings(
            title: "Notifications are off",
            text: "In System Settings, turn on \"Allow notifications\" for Agent Terminal and choose Banners or Alerts."
        )
    }

    private static func offerSettings(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Open System Settings")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        let page = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id="
        guard let url = URL(string: page + (Bundle.main.bundleIdentifier ?? "")) else { return }
        NSWorkspace.shared.open(url)
    }
}
