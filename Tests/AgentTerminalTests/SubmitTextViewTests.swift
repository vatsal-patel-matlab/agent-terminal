import AppKit
import Testing
@testable import AgentTerminal

@MainActor
@Test func tabLeavesTheTextAndOptionTabTypesATab() {
    let view = SubmitTextView(frame: .zero)
    view.string = "a"
    view.setSelectedRange(NSRange(location: 1, length: 0))
    view.doCommand(by: #selector(NSResponder.insertTab(_:)))
    view.doCommand(by: #selector(NSResponder.insertBacktab(_:)))
    #expect(view.string == "a")
    view.doCommand(by: #selector(NSResponder.insertTabIgnoringFieldEditor(_:)))
    #expect(view.string == "a\t")
}
