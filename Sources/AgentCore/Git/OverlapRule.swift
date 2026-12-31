import Foundation

/// A pane in a worktree, or a worktree without a pane.
public struct PaneGitPlace: Equatable, Sendable {
    public var pane: PaneID?
    public var tabTitle: String
    public var worktreePath: String?
    public var repositoryPath: String?
    public var agentRunning: Bool
    public var changedFiles: [String]

    public init(
        pane: PaneID?, tabTitle: String, worktreePath: String?, repositoryPath: String?,
        agentRunning: Bool, changedFiles: [String]
    ) {
        self.pane = pane
        self.tabTitle = tabTitle
        self.worktreePath = worktreePath
        self.repositoryPath = repositoryPath
        self.agentRunning = agentRunning
        self.changedFiles = changedFiles
    }
}

public struct OverlapWarning: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case sameFolder, sameFile }

    public var kind: Kind
    public var pane: PaneID?
    public var worktreePath: String?
    public var text: String
    public var file: String?

    public init(kind: Kind, pane: PaneID?, worktreePath: String?, text: String, file: String?) {
        self.kind = kind
        self.worktreePath = worktreePath
        self.pane = pane
        self.text = text
        self.file = file
    }
}

public enum OverlapRule {
    public static func warnings(places: [PaneGitPlace]) -> [OverlapWarning] {
        var result: [OverlapWarning] = []
        result.append(contentsOf: sameFolder(places))
        result.append(contentsOf: sameFile(places))
        return result
    }

    private static func sameFolder(_ places: [PaneGitPlace]) -> [OverlapWarning] {
        var warnings: [OverlapWarning] = []
        for (index, place) in places.enumerated() {
            guard place.agentRunning, let path = place.worktreePath, !path.isEmpty else { continue }
            for other in places[(index + 1)...] {
                guard other.agentRunning, other.worktreePath == path else { continue }
                warnings.append(
                    OverlapWarning(
                        kind: .sameFolder, pane: place.pane, worktreePath: path,
                        text: "Shared with \(other.tabTitle)", file: nil
                    )
                )
                warnings.append(
                    OverlapWarning(
                        kind: .sameFolder, pane: other.pane, worktreePath: path,
                        text: "Shared with \(place.tabTitle)", file: nil
                    )
                )
            }
        }
        return warnings
    }

    private static func sameFile(_ places: [PaneGitPlace]) -> [OverlapWarning] {
        var warnings: [OverlapWarning] = []
        for (index, place) in places.enumerated() {
            guard let repo = place.repositoryPath, let worktree = place.worktreePath else { continue }
            let files = Set(place.changedFiles)
            if files.isEmpty { continue }
            for other in places[(index + 1)...] {
                guard other.repositoryPath == repo, other.worktreePath != worktree else { continue }
                let shared = files.intersection(other.changedFiles).sorted()
                for file in shared {
                    warnings.append(fileWarning(place, other: other, file: file))
                    warnings.append(fileWarning(other, other: place, file: file))
                }
            }
        }
        return warnings
    }

    private static func fileWarning(_ place: PaneGitPlace, other: PaneGitPlace, file: String) -> OverlapWarning {
        let name = GitBarText.displayBranch(worktreeLabel(other))
        let shown = name.isEmpty ? other.tabTitle : name
        return OverlapWarning(
            kind: .sameFile, pane: place.pane, worktreePath: place.worktreePath,
            text: "Also changed in \(shown)", file: file
        )
    }

    private static func worktreeLabel(_ place: PaneGitPlace) -> String {
        if let path = place.worktreePath {
            return (path as NSString).lastPathComponent
        }
        return place.tabTitle
    }
}
