import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

@MainActor
struct UpdateControllerTests {
    private final class Record {
        var quits = 0
        var replaced: [(path: String, reopen: Bool)] = []
        var onQuit: () -> Void = {}
    }

    private let record = Record()
    private nonisolated static let list = Data(#"[{"tag_name":"v0.1.5","body":"- New","assets":[{"name":"AgentTerminal.zip"}]}]"#.utf8)

    private func make(
        mayReplace: Bool = true, answer: Data = list, download: Result<String, UpdateProblem> = .success("/new.app")
    ) throws -> UpdateController {
        let name = "update-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return UpdateController(
            current: AppVersion("0.1.4"), mayReplace: mayReplace,
            actions: .init(
                fetch: { answer }, download: { _ in download },
                quit: { [record] in record.quits += 1; record.onQuit() },
                replace: { [record] in record.replaced.append(($0, $1)) }
            ),
            defaults: defaults
        )
    }

    @Test func checkingAloneNeverInstalls() async throws {
        let updates = try make()
        await updates.check(asked: false)
        updates.appWillClose()
        #expect(updates.newer.count == 1)
        #expect(record.quits == 0 && record.replaced.isEmpty)
    }

    @Test func restartReplacesAndReopens() async throws {
        let updates = try make()
        record.onQuit = { updates.appWillClose() }
        await updates.check(asked: false)
        await updates.install(.now)
        #expect(record.replaced.map(\.path) == ["/new.app"])
        #expect(record.replaced.first?.reopen == true)
    }

    @Test func refusingToQuitCancelsTheRestart() async throws {
        let updates = try make()
        await updates.check(asked: false)
        await updates.install(.now)
        #expect(record.quits == 1)
        updates.appWillClose()
        #expect(record.replaced.isEmpty)
    }

    @Test func updateAtQuitDoesNotReopenAndCanBeCancelled() async throws {
        let updates = try make()
        await updates.check(asked: false)
        await updates.install(.atQuit)
        #expect(record.quits == 0 && updates.installsAtQuit)
        updates.cancelInstallAtQuit()
        updates.appWillClose()
        #expect(record.replaced.isEmpty)
        await updates.install(.atQuit)
        updates.appWillClose()
        #expect(record.replaced.map(\.reopen) == [false])
    }

    @Test func aFailedDownloadLeavesTheAppOpen() async throws {
        let updates = try make(download: .failure(UpdateProblem(text: "damaged")))
        await updates.check(asked: false)
        await updates.install(.now)
        #expect(updates.step == .failed("damaged"))
        #expect(record.quits == 0)
    }

    @Test func aCopyOutsideApplicationsIsLeftAlone() async throws {
        let updates = try make(mayReplace: false)
        await updates.check(asked: false)
        await updates.install(.now)
        #expect(record.quits == 0)
    }

    @Test func onlyAnAskedCheckShowsItsFailure() async throws {
        let updates = try make(answer: Data("broken".utf8))
        await updates.check(asked: false)
        #expect(updates.step == .idle)
        await updates.check(asked: true)
        #expect(updates.step != .idle)
    }
}
