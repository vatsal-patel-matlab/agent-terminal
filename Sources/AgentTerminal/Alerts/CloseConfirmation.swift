import AppKit

enum CloseConfirmation {
    static func confirmClose(
        message: String,
        detail: String = "A command may still be running in that shell."
    ) -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func detail(running: Bool, queued: Int, tabs: Int) -> String {
        var parts: [String] = []
        if running {
            parts.append("A command may still be running in that shell.")
        }
        if queued > 0 {
            let prompts = queued == 1 ? "1 queued prompt" : "\(queued) queued prompts"
            if tabs > 1 {
                parts.append("\(prompts) in \(tabs) tabs will be lost.")
            } else {
                parts.append("\(prompts) will be lost.")
            }
        }
        return parts.joined(separator: " ")
    }

    /// Return is Cancel, because a wrong key would close several agents or delete something.
    static func confirmStopAll(message: String, detail: String, button: String = "Stop") -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: button)
        alert.buttons.first?.keyEquivalent = "\r"
        return alert.runModal() == .alertSecondButtonReturn
    }
}
