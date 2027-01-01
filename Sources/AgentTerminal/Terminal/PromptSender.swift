import AppKit
import SwiftTerm

/// Pastes one prompt as a block, then sends Return. The only place that writes a prompt into a pane.
enum PromptSender {
    static let returnDelay: TimeInterval = 0.1

    static func send(_ text: String, to view: AgentTerminalView) {
        paste(text, to: view)
        DispatchQueue.main.asyncAfter(deadline: .now() + returnDelay) {
            view.send(data: [0x0d][...])
        }
    }

    /// Long enough that Esc is a key of its own and not the start of the paste that follows.
    static let escapeDelay: TimeInterval = 0.5

    static func pressEscape(in view: AgentTerminalView) {
        view.send(data: [0x1b][...])
    }

    /// Without Return. The text must have no control characters.
    static func paste(_ text: String, to view: AgentTerminalView) {
        let isBlock = view.getTerminal().bracketedPasteMode
        var bytes = isBlock ? EscapeSequences.bracketedPasteStart : []
        bytes.append(contentsOf: text.utf8)
        bytes.append(contentsOf: isBlock ? EscapeSequences.bracketedPasteEnd : [])
        view.send(data: bytes[...])
    }
}

enum PromptProblem {
    static let notReady = "Claude is not ready for a prompt."

    static func show(reason: String, text: String) {
        let alert = NSAlert()
        alert.messageText = reason
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
