import Foundation

public struct HandoffParts: Equatable, Sendable {
    public var includeTask: Bool
    public var includeSummary: Bool
    public var includeChangedFiles: Bool
    public var includeBranch: Bool
    public var taskText: String
    public var summary: String
    public var changedFiles: [String]
    public var branch: String
    public var commit: String

    public init(
        includeTask: Bool = true,
        includeSummary: Bool = true,
        includeChangedFiles: Bool = true,
        includeBranch: Bool = true,
        taskText: String = "",
        summary: String = "",
        changedFiles: [String] = [],
        branch: String = "",
        commit: String = ""
    ) {
        self.includeTask = includeTask
        self.includeSummary = includeSummary
        self.includeChangedFiles = includeChangedFiles
        self.includeBranch = includeBranch
        self.taskText = taskText
        self.summary = summary
        self.changedFiles = changedFiles
        self.branch = branch
        self.commit = commit
    }
}

public enum HandoffBuild: Equatable, Sendable {
    case ready(String)
    case refused(String)
}

public struct HandoffCandidate: Equatable, Sendable {
    public var pane: PaneID
    public var projectFolder: String

    public init(pane: PaneID, projectFolder: String) {
        self.pane = pane
        self.projectFolder = projectFolder
    }
}

/// Builds the handoff text. Hidden characters are shown; too long is refused.
public enum HandoffText {
    public static let maxFiles = 50
    public static let summaryPrompt =
        "Write a short handoff note: what is done, what is missing, what to watch out for. Do not change any files."
    public static let tooLong = "A prompt can have at most 20,000 characters."
    public static let empty = "The handoff text is empty."

    public static func build(_ parts: HandoffParts) -> HandoffBuild {
        var blocks: [String] = []
        if parts.includeTask {
            blocks.append(block(title: "Task", body: VisibleText.show(parts.taskText)))
        }
        if parts.includeSummary {
            blocks.append(block(title: "Summary", body: VisibleText.show(parts.summary)))
        }
        if parts.includeChangedFiles {
            blocks.append(block(title: "Changed files", body: filesBody(parts.changedFiles)))
        }
        if parts.includeBranch {
            let line = VisibleText.show(parts.branch) + " " + VisibleText.show(parts.commit)
            blocks.append(block(title: "Branch and commit", body: line.trimmingCharacters(in: .whitespaces)))
        }
        let text = blocks.joined(separator: "\n\n")
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .refused(empty)
        }
        if text.count > QueueText.promptLimit {
            return .refused(tooLong)
        }
        return .ready(text)
    }

    public static func sameProject(_ left: String, _ right: String) -> Bool {
        left == right
    }

    /// Other projects are left out. The caller still chooses among these.
    public static func offered(
        _ candidates: [HandoffCandidate],
        sourceProject: String
    ) -> [HandoffCandidate] {
        candidates.filter { sameProject($0.projectFolder, sourceProject) }
    }

    private static func filesBody(_ files: [String]) -> String {
        let shown = files.map(VisibleText.show)
        if shown.count <= maxFiles {
            return shown.joined(separator: "\n")
        }
        let kept = shown.prefix(maxFiles)
        let extra = shown.count - maxFiles
        return (Array(kept) + ["and \(extra) more"]).joined(separator: "\n")
    }

    private static func block(title: String, body: String) -> String {
        body.isEmpty ? title : title + "\n" + body
    }
}

/// The handoff text in memory. Named apart from the sheet's draft.
public struct HandoffMemory: Equatable, Sendable {
    public var parts: HandoffParts
    public var editedText: String?
    public var waitingForSummary: Bool

    public init(parts: HandoffParts, editedText: String? = nil, waitingForSummary: Bool = false) {
        self.parts = parts
        self.editedText = editedText
        self.waitingForSummary = waitingForSummary
    }

    public var shownText: String? {
        if let editedText { return editedText }
        if case .ready(let text) = HandoffText.build(parts) { return text }
        return nil
    }

    public mutating func askForSummary() {
        waitingForSummary = true
    }

    /// The next Stop fills the summary. A later Stop does nothing unless asked again.
    public mutating func applyStop(lastMessage: String?) {
        guard waitingForSummary else { return }
        waitingForSummary = false
        if let lastMessage {
            parts.summary = lastMessage
        }
    }

    /// A failed or cancelled send leaves the text as it is.
    public mutating func noteSend(succeeded: Bool) {
        guard succeeded else { return }
        editedText = nil
    }
}
