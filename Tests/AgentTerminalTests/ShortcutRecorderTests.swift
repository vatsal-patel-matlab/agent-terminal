import AgentCore
import AppKit
import Testing
@testable import AgentTerminal

@MainActor
@Suite struct ShortcutRecorderTests {
    private func keys(_ text: String) throws -> Shortcut { try #require(Shortcut(text: text)) }

    @Test func aPressIsReadAsTheKeyItself() {
        #expect(Shortcut(keyCode: 24, character: "=", flags: [.command, .shift])?.text == "shift+cmd+=")
        #expect(Shortcut(keyCode: 45, character: "N", flags: [.command, .shift, .capsLock])?.text == "shift+cmd+n")
        #expect(Shortcut(keyCode: 30, character: "+", flags: .command)?.text == "cmd++")
        #expect(Shortcut(keyCode: 41, character: "ö", flags: [.command, .control])?.text == "ctrl+cmd+ö")
        #expect(Shortcut(keyCode: 123, character: "\u{F702}", flags: [.command, .numericPad, .function])?.text == "cmd+left")
        #expect(Shortcut(keyCode: 36, character: "\r", flags: .command)?.text == "cmd+enter")
        #expect(Shortcut(keyCode: 96, character: "\u{F708}", flags: .command) == nil)
        #expect(Shortcut(keyCode: 24, character: "", flags: .command) == nil)
    }

    @Test func newKeysAreStoredAndRecordingEnds() throws {
        let settings = SettingsStore()
        let recorder = ShortcutRecorder(settings: settings)
        recorder.start(.agents)
        recorder.record(try keys("cmd+j"))
        #expect(settings.shortcuts.shortcut(for: .agents)?.text == "cmd+j")
        #expect(recorder.action == nil)
        recorder.reset(.agents)
        #expect(settings.settings.shortcuts.isEmpty)
    }

    @Test func escapeCancelsAndDeleteRemoves() throws {
        let settings = SettingsStore()
        let recorder = ShortcutRecorder(settings: settings)
        recorder.start(.agents)
        recorder.record(try keys("escape"))
        #expect(recorder.action == nil && settings.settings.shortcuts.isEmpty)
        recorder.start(.agents)
        recorder.record(try keys("delete"))
        #expect(settings.shortcuts.shortcut(for: .agents) == nil)
        recorder.resetAll()
        #expect(settings.shortcuts.shortcut(for: .agents) == AppAction.agents.defaultShortcut)
    }

    @Test func refusedKeysAreExplainedAndRecordingGoesOn() throws {
        let settings = SettingsStore()
        let recorder = ShortcutRecorder(settings: settings)
        recorder.start(.agents)
        for bad in [try keys("ctrl+c"), try keys("cmd+q"), try keys("shift+cmd+/"), nil] {
            recorder.record(bad)
            #expect(recorder.refusal != nil)
            #expect(recorder.action == .agents)
        }
        #expect(settings.settings.shortcuts.isEmpty)
        recorder.stop()
    }

    @Test func aClashChangesNothingUntilTheUserDecides() throws {
        let settings = SettingsStore()
        let recorder = ShortcutRecorder(settings: settings)
        recorder.start(.agents)
        recorder.record(try keys("cmd+t"))
        #expect(settings.settings.shortcuts.isEmpty)
        let clash = try #require(recorder.clash)
        #expect(clash.owner == .newTab)
        recorder.settle(clash)
        #expect(settings.shortcuts.shortcut(for: .agents)?.text == "cmd+t")
        #expect(settings.shortcuts.shortcut(for: .newTab) == nil)
        // Its own keys are taken now, so a reset asks too.
        recorder.clash = nil
        recorder.reset(.newTab)
        #expect(recorder.clash?.owner == .agents)
    }

    @Test func labelsFollowTheSettings() throws {
        let settings = SettingsStore()
        let workspace = try PracticeHome.workspace(settings: settings)
        workspace.showShortcutKeys()
        settings.update { $0.shortcuts = ["fillChanges": "cmd+j", "newTab": ""] }
        #expect(workspace.gitPanel.shortcuts.shortcut(for: .fillChanges)?.text == "cmd+j")
    }
}
