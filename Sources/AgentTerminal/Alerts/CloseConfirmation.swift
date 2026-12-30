import AppKit

enum CloseConfirmation {
    static func confirmClose(message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = "A command may still be running in that shell."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}