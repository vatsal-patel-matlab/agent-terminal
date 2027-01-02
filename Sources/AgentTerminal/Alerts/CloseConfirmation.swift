import AppKit

enum CloseConfirmation {
    /// Every yes-or-no question is built here. `button` is the first answer; nil makes a notice with "OK".
    /// With `destroys`, no key presses the button: Esc cancels and Return does nothing.
    @MainActor
    static func question(
        _ text: String, detail: String, button: String?, cancel: String = "Cancel", destroys: Bool = false
    ) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = text
        alert.informativeText = detail
        let yes = button.map { alert.addButton(withTitle: $0) }
        let no = alert.addButton(withTitle: button == nil ? "OK" : cancel)
        if destroys, let yes {
            yes.keyEquivalent = ""
            yes.hasDestructiveAction = true
            no.keyEquivalent = "\u{1b}"
        }
        return alert
    }

    @MainActor
    static func confirmClose(
        message: String,
        detail: String = "A command may still be running in that shell."
    ) -> Bool {
        let alert = question(message, detail: detail, button: "Close")
        alert.alertStyle = .warning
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

    /// A wrong key would close several agents, so no key does.
    @MainActor
    static func confirmStopAll(message: String, detail: String, button: String = "Stop") -> Bool {
        let alert = question(message, detail: detail, button: button, destroys: true)
        alert.alertStyle = .warning
        return alert.runModal() == .alertFirstButtonReturn
    }
}
