import AgentCore
import Foundation
import Testing

@Test func refusesBrokenJSON() throws {
    let cases: [(String, String)] = [
        ("empty", ""),
        ("cut", "{\"hooks\":"),
        ("comments", "{ /* no */ }"),
        ("list", "[]"),
        ("hooks-list", "{\"hooks\": []}"),
        ("event-object", "{\"hooks\": {\"Stop\": {}}}"),
    ]
    for item in cases {
        let folder = try uniqueFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("settings.json")
        let original = Data(item.1.utf8)
        try original.write(to: url)
        let file = ClaudeSettingsFile(fileURL: url, now: Date(timeIntervalSince1970: 1_767_096_305))
        #expect(throws: ClaudeSettingsError.self) {
            _ = try file.prepare(connecting: true)
        }
        #expect(try Data(contentsOf: url) == original)
        let backups = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.contains("agent-terminal-backup") }
        #expect(backups.isEmpty)
    }
}

@Test func backupHasTheOldBytesAndPrivatePermissions() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("settings.json")
    let original = Data("{}\n".utf8)
    try original.write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    let now = Date(timeIntervalSince1970: 1_767_096_305)
    let file = ClaudeSettingsFile(fileURL: url, now: now)
    let prepared = try file.prepare(connecting: true)
    try file.apply(prepared)
    let backupName = try #require(prepared.backupFileName)
    let backup = folder.appendingPathComponent(backupName)
    #expect(try Data(contentsOf: backup) == original)
    let mode = try FileManager.default.attributesOfItem(atPath: backup.path)[.posixPermissions] as? NSNumber
    #expect(mode?.intValue == 0o600)
}

@Test func failedBackupStopsTheChange() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("settings.json")
    let original = Data("{}".utf8)
    try original.write(to: url)
    let now = Date(timeIntervalSince1970: 1_767_096_305)
    let file = ClaudeSettingsFile(fileURL: url, now: now)
    let prepared = try file.prepare(connecting: true)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    }
    #expect(throws: ClaudeSettingsError.backupFailed) {
        try file.apply(prepared)
    }
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    #expect(try Data(contentsOf: url) == original)
}

@Test func existingBackupIsNeverOverwritten() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("settings.json")
    try Data("{}".utf8).write(to: url)
    let now = Date(timeIntervalSince1970: 1_767_096_305)
    let file = ClaudeSettingsFile(fileURL: url, now: now)
    let prepared = try file.prepare(connecting: true)
    let backupName = try #require(prepared.backupFileName)
    let backup = folder.appendingPathComponent(backupName)
    let sentinel = Data("keep-me".utf8)
    try sentinel.write(to: backup)
    #expect(throws: ClaudeSettingsError.backupExists) {
        try file.apply(prepared)
    }
    #expect(try Data(contentsOf: backup) == sentinel)
    #expect(try Data(contentsOf: url) == Data("{}".utf8))
}

@Test func linkStaysALink() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let real = folder.appendingPathComponent("real.json")
    let link = folder.appendingPathComponent("settings.json")
    try Data("{}".utf8).write(to: real)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    let file = ClaudeSettingsFile(fileURL: link, now: Date(timeIntervalSince1970: 1_767_096_305))
    let prepared = try file.prepare(connecting: true)
    try file.apply(prepared)
    var isLink: ObjCBool = false
    FileManager.default.fileExists(atPath: link.path, isDirectory: &isLink)
    let dest = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
    #expect(dest.hasSuffix("real.json"))
    #expect(try ClaudeHooks.state(of: String(contentsOf: real, encoding: .utf8)) == .connected)
}

@Test func permissionsAreKept() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("settings.json")
    try Data("{}".utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    let file = ClaudeSettingsFile(fileURL: url, now: Date(timeIntervalSince1970: 1_767_096_305))
    try file.apply(try file.prepare(connecting: true))
    let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
    #expect(mode?.intValue == 0o600)
}

@Test func fileChangedMeanwhileIsNotOverwritten() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("settings.json")
    try Data("{}".utf8).write(to: url)
    let file = ClaudeSettingsFile(fileURL: url, now: Date(timeIntervalSince1970: 1_767_096_305))
    let prepared = try file.prepare(connecting: true)
    try Data("{\"ok\":true}".utf8).write(to: url)
    #expect(throws: ClaudeSettingsError.fileChanged) {
        try file.apply(prepared)
    }
    #expect(try Data(contentsOf: url) == Data("{\"ok\":true}".utf8))
}

@Test func missingFileInExistingFolder() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("settings.json")
    let file = ClaudeSettingsFile(fileURL: url, now: Date(timeIntervalSince1970: 1_767_096_305))
    let prepared = try file.prepare(connecting: true)
    #expect(prepared.backupFileName == nil)
    try file.apply(prepared)
    #expect(try ClaudeHooks.state(of: String(contentsOf: url, encoding: .utf8)) == .connected)
}

@Test func missingFolderChangesNothing() {
    let url = URL(fileURLWithPath: "/tmp/agent-terminal-missing-\(UUID().uuidString)/settings.json")
    let file = ClaudeSettingsFile(fileURL: url, now: Date())
    #expect(throws: ClaudeSettingsError.claudeNotFound) {
        _ = try file.prepare(connecting: true)
    }
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@Test func connectingTwiceMakesNoSecondBackup() throws {
    let folder = try uniqueFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("settings.json")
    try Data("{}".utf8).write(to: url)
    let file = ClaudeSettingsFile(fileURL: url, now: Date(timeIntervalSince1970: 1_767_096_305))
    try file.apply(try file.prepare(connecting: true))
    let afterFirst = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        .filter { $0.contains("agent-terminal-backup") }
    #expect(afterFirst.count == 1)
    let again = try file.prepare(connecting: true)
    #expect(again.writes == false)
    #expect(again.backupFileName == nil)
    try file.apply(again)
    let afterSecond = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        .filter { $0.contains("agent-terminal-backup") }
    #expect(afterSecond.count == 1)
}

private func uniqueFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("agent-terminal-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
