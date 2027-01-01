import AgentCore
import Foundation
import Testing

@Suite struct AlertHistoryTests {
    private func entry(
        _ text: String, place: String = "shop · api", kind: AlertHistory.Kind = .done, request: UUID? = nil
    ) -> AlertHistory.Entry {
        .init(date: Date(timeIntervalSince1970: 0), pane: PaneID(), place: place, kind: kind, text: text, request: request)
    }

    @Test func newestIsFirstAndOldOnesFallOut() {
        var history = AlertHistory()
        for number in 0 ..< AlertHistory.limit + 3 { history.add(entry("\(number)")) }
        #expect(history.entries.count == AlertHistory.limit)
        #expect(history.entries.first?.text == "\(AlertHistory.limit + 2)")
        #expect(history.entries.last?.text == "3")
        history.clear()
        #expect(history.entries.isEmpty)
    }

    @Test func aRequestIsListedOnce() {
        var history = AlertHistory()
        let request = UUID()
        history.add(entry("Run: date", kind: .permission, request: request))
        history.add(entry("Open the tab to answer.", kind: .permission, request: request))
        history.add(entry("Run: ls", kind: .permission, request: UUID()))
        history.add(entry("done"))
        history.add(entry("done"))
        #expect(history.entries.map(\.text) == ["done", "done", "Run: ls", "Run: date"])
    }

    @Test func notShownIsNoted() {
        var history = AlertHistory()
        let first = entry("a")
        history.add(first)
        history.add(entry("b"))
        history.markNotShown(first.id)
        history.markNotShown(UUID())
        #expect(history.entries.map(\.wasShown) == [true, false])
    }

    @Test func everyWordMustMatchSomewhere() {
        var history = AlertHistory()
        history.add(entry("The café page is ready"))
        history.add(entry("Run: npm test", place: "blog · tests", kind: .permission))
        #expect(history.matching("").count == 2)
        #expect(history.matching("  \n ").count == 2)
        #expect(history.matching("CAFE shop").map(\.place) == ["shop · api"])
        #expect(history.matching("permission npm blog").count == 1)
        #expect(history.matching("npm shop").isEmpty)
        #expect(history.matching("[.*(").isEmpty)
    }

    @Test func onlyAlertingStatusesHaveAKind() {
        #expect(AlertHistory.Kind(.waitingPermission) == .permission)
        #expect(AlertHistory.Kind(.working) == nil)
        for kind in AlertHistory.Kind.allCases { #expect(!kind.title.isEmpty) }
    }
}
