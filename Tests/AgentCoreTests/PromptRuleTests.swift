import AgentCore
import Foundation
import Testing

private let ready = PromptRule.Situation(
    paneOpen: true, status: .ready, hasRunningCommand: true, bracketedPaste: true, hasUnsentText: false
)

@Test func sendsOnlyWhenEveryConditionIsTrue() {
    #expect(PromptRule.maySend("hello", in: ready))
    var closed = ready
    closed.paneOpen = false
    #expect(!PromptRule.maySend("hello", in: closed))
    for status: AgentStatus in [.noAgent, .working, .waitingPermission, .askingQuestion, .failed] {
        var situation = ready
        situation.status = status
        #expect(!PromptRule.maySend("hello", in: situation))
    }
    var done = ready
    done.status = .done
    #expect(PromptRule.maySend("hello", in: done))
    var idle = ready
    idle.hasRunningCommand = false
    #expect(!PromptRule.maySend("hello", in: idle))
    var pasteOff = ready
    pasteOff.bracketedPaste = false
    #expect(!PromptRule.maySend("hello", in: pasteOff))
    var typed = ready
    typed.hasUnsentText = true
    #expect(!PromptRule.maySend("hello", in: typed))
    #expect(!PromptRule.maySend("  \n", in: ready))
}

@Test func escapeSequencesAreRemoved() {
    #expect(PromptRule.cleaned("say \u{1B}[201~ hello") == "say [201~ hello")
    #expect(PromptRule.cleaned("a\nb\tc") == "a\nb\tc")
    #expect(PromptRule.cleaned("keep 🍵") == "keep 🍵")
}

@Test func newLinesStay() {
    #expect(PromptRule.cleaned("one\ntwo") == "one\ntwo")
}

@Test func onlySpacesIsNotSent() {
    #expect(!PromptRule.maySend("   ", in: ready))
    #expect(!PromptRule.maySend("", in: ready))
}

@MainActor
@Test func typingBlocksAReply() {
    let store = AgentStore()
    let pane = PaneID()
    store.add(pane: pane)
    store.handleKey(.other, pane: pane)
    #expect(store.hasUnsentText(in: pane))
    var situation = ready
    situation.hasUnsentText = store.hasUnsentText(in: pane)
    #expect(!PromptRule.maySend("hello", in: situation))
}

@MainActor
@Test func returnClearsTheDraft() throws {
    let store = AgentStore()
    let pane = PaneID()
    store.add(pane: pane)
    store.handleKey(.other, pane: pane)
    store.handleKey(.submit, pane: pane)
    #expect(!store.hasUnsentText(in: pane))
    store.handleKey(.other, pane: pane)
    store.handleHook(
        paneIDText: pane.rawValue.uuidString,
        body: try JSONSerialization.data(withJSONObject: [
            "session_id": "s", "hook_event_name": "UserPromptSubmit",
        ])
    )
    #expect(!store.hasUnsentText(in: pane))
}
