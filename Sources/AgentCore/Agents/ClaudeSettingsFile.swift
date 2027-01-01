import Foundation

public struct ClaudeSettingsPreparation: Equatable, Sendable {
    public let originalBytes: Data
    public let newBytes: Data
    public let backupFileName: String?
    public let state: ClaudeHooks.State
    public let resolvedURL: URL
    public let fileExisted: Bool
    /// The status line before the change.
    public let statusLine: ClaudeStatusLine.Kind

    public var writes: Bool { originalBytes != newBytes }
}

public enum ClaudeSettingsError: Error, Equatable {
    case claudeNotFound
    case notJSON
    case notAnObject
    case hooksWrongShape
    case fileChanged
    case backupExists
    case backupFailed
    case otherKeysChanged
    case writeFailed
    case unreadable
}

public struct ClaudeSettingsFile {
    private let fileURL: URL
    private let now: Date
    private let fileManager: FileManager

    public init(fileURL: URL, now: Date, fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.now = now
        self.fileManager = fileManager
    }

    public func prepare(connecting: Bool) throws -> ClaudeSettingsPreparation {
        let folder = fileURL.deletingLastPathComponent()
        let resolved = fileURL.resolvingSymlinksInPath()
        let existed = fileManager.fileExists(atPath: resolved.path)
        if !existed, !fileManager.fileExists(atPath: folder.path) {
            throw ClaudeSettingsError.claudeNotFound
        }
        let originalBytes: Data
        if existed {
            originalBytes = try Data(contentsOf: resolved)
        } else {
            originalBytes = Data("{}".utf8)
        }
        let originalText = String(data: originalBytes, encoding: .utf8) ?? ""
        let newText: String
        let state: ClaudeHooks.State
        let statusLine: ClaudeStatusLine.Kind
        do {
            state = try ClaudeHooks.state(of: originalText)
            statusLine = try ClaudeHooks.statusReport(of: originalText).kind
            if connecting {
                newText = try ClaudeHooks.applyingConnection(to: originalText)
            } else {
                newText = try ClaudeHooks.removingConnection(from: originalText)
            }
        } catch let error as ClaudeHooks.Error {
            throw mapHooksError(error)
        }
        let newBytes = Data(newText.utf8)
        try ensureOtherKeysUnchanged(original: originalBytes, new: newBytes)
        let backupName: String?
        if existed, originalBytes != newBytes {
            backupName = "\(fileURL.lastPathComponent).agent-terminal-backup-\(stamp)"
        } else {
            backupName = nil
        }
        return ClaudeSettingsPreparation(
            originalBytes: originalBytes,
            newBytes: newBytes,
            backupFileName: backupName,
            state: state,
            resolvedURL: resolved,
            fileExisted: existed,
            statusLine: statusLine
        )
    }

    public func apply(_ prepared: ClaudeSettingsPreparation) throws {
        let resolved = fileURL.resolvingSymlinksInPath()
        let existsNow = fileManager.fileExists(atPath: resolved.path)
        if prepared.fileExisted != existsNow {
            throw ClaudeSettingsError.fileChanged
        }
        if existsNow {
            let current = try Data(contentsOf: resolved)
            if current != prepared.originalBytes {
                throw ClaudeSettingsError.fileChanged
            }
        }
        guard prepared.writes else { return }
        try ensureOtherKeysUnchanged(original: prepared.originalBytes, new: prepared.newBytes)
        if let backupName = prepared.backupFileName {
            let backupURL = resolved.deletingLastPathComponent().appendingPathComponent(backupName)
            if fileManager.fileExists(atPath: backupURL.path) {
                throw ClaudeSettingsError.backupExists
            }
            do {
                try prepared.originalBytes.write(to: backupURL, options: .atomic)
                try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupURL.path)
            } catch {
                throw ClaudeSettingsError.backupFailed
            }
        }
        let permissions = existingPermissions(at: resolved)
        do {
            try prepared.newBytes.write(to: resolved, options: .atomic)
        } catch {
            throw ClaudeSettingsError.writeFailed
        }
        if let permissions {
            try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: resolved.path)
        }
    }

    private var stamp: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        formatter.timeZone = TimeZone.current
        return formatter.string(from: now)
    }

    private func existingPermissions(at url: URL) -> NSNumber? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        return attributes?[.posixPermissions] as? NSNumber
    }

    private func ensureOtherKeysUnchanged(original: Data, new: Data) throws {
        let oldDict = try dictionary(original), newDict = try dictionary(new)
        let ours: Set = ["hooks", Self.statusLineKey]
        let oldKeys = Set(oldDict.keys).subtracting(ours)
        let isSafe = try oldKeys == Set(newDict.keys).subtracting(ours)
            && oldKeys.allSatisfy { jsonEqual(oldDict[$0], newDict[$0]) }
            && jsonEqual(usersStatusLine(in: original), usersStatusLine(in: new))
        guard isSafe else {
            Log.settings.error("settings write blocked: top-level keys changed")
            throw ClaudeSettingsError.otherKeysChanged
        }
    }

    /// What Disconnect would leave, so a status line that could not be put back is never written.
    private func usersStatusLine(in bytes: Data) throws -> Any? {
        let text = try ClaudeHooks.removingConnection(from: String(decoding: bytes, as: UTF8.self))
        return try dictionary(Data(text.utf8))[Self.statusLineKey]
    }

    private func dictionary(_ bytes: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw ClaudeSettingsError.notAnObject
        }
        return object
    }

    private static let statusLineKey = "statusLine"

    private func jsonEqual(_ left: Any?, _ right: Any?) -> Bool {
        switch (left, right) {
        case (nil, nil):
            return true
        case let (left as NSObject, right as NSObject):
            return left.isEqual(right)
        default:
            return false
        }
    }

    private func mapHooksError(_ error: ClaudeHooks.Error) -> ClaudeSettingsError {
        switch error {
        case .notJSON: return .notJSON
        case .notAnObject: return .notAnObject
        case .hooksWrongShape: return .hooksWrongShape
        }
    }
}
