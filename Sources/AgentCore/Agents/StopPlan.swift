import Foundation

public struct StopTab: Equatable, Sendable {
    public var pane: PaneID
    public var name: String
    public var hasAgent: Bool
    public var project: String
    public var goal: String?
    public var queuedPrompts: [String]

    public init(
        pane: PaneID, name: String, hasAgent: Bool, project: String = "", goal: String? = nil,
        queuedPrompts: [String] = []
    ) {
        self.pane = pane
        self.name = name
        self.hasAgent = hasAgent
        self.project = project
        self.goal = goal
        self.queuedPrompts = queuedPrompts
    }
}

/// Which tabs Stop all closes, and the text of the one question. Closing stays with `closeTab`.
public enum StopPlan {
    public enum Group: Equatable, Sendable {
        case project(String)
        case goal(String)
    }

    public struct Question: Equatable, Sendable {
        public var message: String
        public var detail: String
        /// Return means Cancel. The caller shows Cancel as the default button.
        public var cancelIsDefault: Bool
    }

    public struct Plan: Equatable, Sendable {
        public var panesToClose: [PaneID]
        public var question: Question?
        public var nothingToStop: Bool { panesToClose.isEmpty }
    }

    public static func make(tabs: [StopTab], group: Group? = nil) -> Plan {
        let chosen = tabs.filter { tab in
            guard tab.hasAgent else { return false }
            switch group {
            case .project(let name): return tab.project == name
            case .goal(let name): return tab.goal == name
            case nil: return true
            }
        }
        guard !chosen.isEmpty else {
            return Plan(panesToClose: [], question: nil)
        }
        let names = chosen.map(\.name).joined(separator: ", ")
        var detail = "The branch and its files stay. You find them in the Git panel."
        let prompts = chosen.flatMap(\.queuedPrompts).filter { !$0.isEmpty }
        if !prompts.isEmpty {
            detail += " These queued prompts will be lost: " + prompts.joined(separator: "; ") + "."
        }
        return Plan(
            panesToClose: chosen.map(\.pane),
            question: Question(message: "Stop \(names)?", detail: detail, cancelIsDefault: true)
        )
    }
}
