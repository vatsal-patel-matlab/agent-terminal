import Foundation

public struct TaskFileReport: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case broken
        case newerVersion
        case skippedTasks(Int)
    }

    public var kind: Kind
    public var keptName: String?

    public init(kind: Kind, keptName: String? = nil) {
        self.kind = kind
        self.keptName = keptName
    }
}

public struct TaskFileLoad: Equatable, Sendable {
    public var list: TaskList
    public var report: TaskFileReport?

    public init(list: TaskList, report: TaskFileReport? = nil) {
        self.list = list
        self.report = report
    }
}

public enum TaskFileError: Error, Equatable {
    case writeFailed
}

/// Reads and writes `tasks.json`. Tests pass a temporary folder.
public struct TaskFile {
    public static let currentVersion = 1
    public static let fileName = "tasks.json"
    public static let fileMode = 0o600
    public static let folderMode = 0o700
    public static let mergedKeepDays = 7
    public static let restartStopReason = "Stopped when the app closed"

    public let path: URL
    private let now: Date
    private let fileManager: FileManager

    /// `path` is the `tasks.json` file. Tests pass a file inside a temporary folder.
    public init(path: URL, now: Date, fileManager: FileManager = .default) {
        self.path = path
        self.now = now
        self.fileManager = fileManager
    }

    public static func defaultPath() -> URL {
        let folder = fileManagerSupport().appendingPathComponent("AgentTerminal", isDirectory: true)
        return folder.appendingPathComponent(fileName)
    }

    public func load() -> TaskFileLoad {
        guard fileManager.fileExists(atPath: path.path) else {
            return TaskFileLoad(list: TaskList())
        }
        let data: Data
        do {
            data = try Data(contentsOf: path)
        } catch {
            Log.app.error("tasks file unreadable")
            return keepAndEmpty(kind: .broken)
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            Log.app.error("tasks file is not an object")
            return keepAndEmpty(kind: .broken)
        }
        guard let version = intValue(object["version"]) else {
            Log.app.error("tasks file has no version")
            return keepAndEmpty(kind: .broken)
        }
        if version > Self.currentVersion {
            Log.app.error("tasks file is a newer version")
            return keepAndEmpty(kind: .newerVersion)
        }
        if version < 1 {
            Log.app.error("tasks file version is not usable")
            return keepAndEmpty(kind: .broken)
        }
        guard let rawTasks = object["tasks"] as? [Any] else {
            Log.app.error("tasks file has no task list")
            return keepAndEmpty(kind: .broken)
        }
        var parsed: [AgentTask] = []
        var skipped = 0
        var seen: Set<UUID> = []
        for item in rawTasks {
            guard let task = decodeTask(item), !seen.contains(task.id) else {
                skipped += 1
                continue
            }
            seen.insert(task.id)
            parsed.append(task)
        }
        var list = TaskList(tasks: parsed)
        list.markRestart()
        list.clearFinished(now: now)
        if skipped > 0 {
            Log.app.error("tasks skipped count=\(skipped, privacy: .public)")
            return TaskFileLoad(list: list, report: TaskFileReport(kind: .skippedTasks(skipped)))
        }
        return TaskFileLoad(list: list)
    }

    public func save(_ list: TaskList) throws {
        try save(list.tasks)
    }

    public func save(_ tasks: [AgentTask]) throws {
        let folder = path.deletingLastPathComponent()
        do {
            if !fileManager.fileExists(atPath: folder.path) {
                try fileManager.createDirectory(
                    at: folder, withIntermediateDirectories: true,
                    attributes: [.posixPermissions: Self.folderMode]
                )
            }
            let payload: [String: Any] = [
                "version": Self.currentVersion,
                "tasks": tasks.map(encodeTask),
            ]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            try writeCompletelyThenSwap(data)
        } catch {
            Log.app.error("tasks file write failed")
            throw TaskFileError.writeFailed
        }
    }

    private func keepAndEmpty(kind: TaskFileReport.Kind) -> TaskFileLoad {
        let kept = moveAside()
        return TaskFileLoad(list: TaskList(), report: TaskFileReport(kind: kind, keptName: kept))
    }

    private func moveAside() -> String? {
        let stamp = Self.stamp(now)
        let kept = path.deletingLastPathComponent()
            .appendingPathComponent("\(Self.fileName).kept-\(stamp)")
        do {
            if fileManager.fileExists(atPath: kept.path) {
                try fileManager.removeItem(at: kept)
            }
            try fileManager.moveItem(at: path, to: kept)
            return kept.lastPathComponent
        } catch {
            Log.app.error("tasks file could not be kept aside")
            return nil
        }
    }

    private func writeCompletelyThenSwap(_ data: Data) throws {
        let folder = path.deletingLastPathComponent()
        let temp = folder.appendingPathComponent("\(Self.fileName).writing")
        if fileManager.fileExists(atPath: temp.path) {
            try fileManager.removeItem(at: temp)
        }
        try data.write(to: temp, options: [])
        try fileManager.setAttributes([.posixPermissions: Self.fileMode], ofItemAtPath: temp.path)
        if fileManager.fileExists(atPath: path.path) {
            _ = try fileManager.replaceItemAt(path, withItemAt: temp)
        } else {
            try fileManager.moveItem(at: temp, to: path)
        }
        try fileManager.setAttributes([.posixPermissions: Self.fileMode], ofItemAtPath: path.path)
    }

    private func encodeTask(_ task: AgentTask) -> [String: Any] {
        var object: [String: Any] = [
            "id": task.id.uuidString,
            "text": task.text,
            "projectFolder": task.projectFolder,
            "usesWorktree": task.usesWorktree,
            "name": task.name,
            "start": encodeStart(task.start),
            "state": task.state.rawValue,
        ]
        if !task.goal.isEmpty { object["goal"] = task.goal }
        if let reason = task.stoppedReason { object["stoppedReason"] = reason }
        if let folder = task.claudeFolder { object["claudeFolder"] = folder }
        if let mergedAt = task.mergedAt { object["mergedAt"] = mergedAt.timeIntervalSince1970 }
        return object
    }

    private func encodeStart(_ start: StartCondition) -> [String: Any] {
        switch start {
        case .now:
            return ["kind": "now"]
        case .afterMerged(let ids):
            return ["kind": "afterMerged", "tasks": ids.map(\.uuidString)]
        case .afterTests(let id):
            return ["kind": "afterTests", "task": id.uuidString]
        }
    }

    private func decodeTask(_ item: Any) -> AgentTask? {
        guard let object = item as? [String: Any] else { return nil }
        guard let idText = object["id"] as? String, let id = UUID(uuidString: idText) else { return nil }
        guard let text = object["text"] as? String else { return nil }
        guard let project = object["projectFolder"] as? String, !project.isEmpty else { return nil }
        guard let name = object["name"] as? String, !name.isEmpty else { return nil }
        guard let stateText = object["state"] as? String, let state = TaskState(rawValue: stateText) else {
            return nil
        }
        guard let start = decodeStart(object["start"]) else { return nil }
        let goal = object["goal"] as? String ?? ""
        let reason = object["stoppedReason"] as? String
        let mergedAt = doubleValue(object["mergedAt"]).map { Date(timeIntervalSince1970: $0) }
        return AgentTask(
            id: id, text: text, projectFolder: project,
            // Files from before this choice: every task had a worktree then.
            usesWorktree: object["usesWorktree"] as? Bool ?? true, name: name, goal: goal,
            start: start, state: state, pane: nil, mergedAt: mergedAt, stoppedReason: reason,
            claudeFolder: (object["claudeFolder"] as? String).flatMap { $0.hasPrefix("/") ? $0 : nil }
        )
    }

    private func decodeStart(_ value: Any?) -> StartCondition? {
        guard let value else { return .now }
        guard let object = value as? [String: Any], let kind = object["kind"] as? String else { return nil }
        switch kind {
        case "now":
            return .now
        case "afterMerged":
            guard let raw = object["tasks"] as? [Any] else { return nil }
            var ids: [UUID] = []
            for item in raw {
                guard let text = item as? String, let id = UUID(uuidString: text) else { return nil }
                ids.append(id)
            }
            return ids.isEmpty ? nil : .afterMerged(ids)
        case "afterTests":
            guard let text = object["task"] as? String, let id = UUID(uuidString: text) else { return nil }
            return .afterTests(id)
        default:
            return nil
        }
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    private static func fileManagerSupport() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }
}

private func intValue(_ value: Any?) -> Int? {
    if let number = value as? Int { return number }
    if let number = value as? NSNumber { return number.intValue }
    return nil
}

private func doubleValue(_ value: Any?) -> Double? {
    if let number = value as? Double { return number }
    if let number = value as? NSNumber { return number.doubleValue }
    return nil
}
