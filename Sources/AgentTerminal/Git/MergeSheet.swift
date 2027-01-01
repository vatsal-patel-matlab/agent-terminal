import AgentCore
import AppKit
import SwiftUI

/// Merge sheet. It never merges by itself; Merge needs a click.
@MainActor
final class MergeSheet: NSObject {
    private var sheet: NSWindow?
    private weak var parent: NSWindow?
    private var model = MergeFormModel()

    struct Actions {
        var runTests: (String) -> Void
        var stopTests: () -> Void
        var offer: (MergeOffer) -> Void
        var review: () -> Void
        var merge: (Bool) -> Void
    }

    /// Every button except Run and Stop closes the sheet first, and that ends running tests.
    func present(on window: NSWindow, title: String, checks: [MergeCheck], testsCommand: String,
                 filesToDelete: [String]?, alsoContains: String? = nil, openTabs: [String] = [], actions: Actions) {
        close()
        parent = window
        model = MergeFormModel()
        model.title = title
        model.checks = checks
        model.testsCommand = testsCommand
        model.filesToDelete = filesToDelete
        model.alsoContains = alsoContains
        model.openTabs = openTabs
        // Closing an agent ends its conversation, so that is never the default.
        model.removeWorktree = filesToDelete != nil && openTabs.isEmpty
        // ponytail: measured once; follow the window's size if people resize it while the sheet is open.
        model.maxHeight = max(MergeForm.leastHeight, window.contentLayoutRect.height - MergeForm.windowMargin)
        let closing: (@escaping () -> Void) -> Void = { [weak self] action in
            actions.stopTests()
            self?.close()
            action()
        }
        let root = MergeForm(
            model: model, onRunTests: actions.runTests, onStopTests: actions.stopTests,
            onOffer: { offer in closing { actions.offer(offer) } },
            onReview: { closing(actions.review) },
            onMerge: { remove in closing { actions.merge(remove) } },
            onCancel: { closing {} }
        )
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: root))
        sheet.styleMask = [.titled]
        ThemedWindows.add(sheet)
        self.sheet = sheet
        window.beginSheet(sheet)
    }

    func showTests(output: String, running: Bool) {
        model.testsOutput = output
        model.testsRunning = running
    }

    func show(checks: [MergeCheck]) {
        model.checks = checks
    }

    func close() {
        guard let sheet, let parent else { return }
        parent.endSheet(sheet)
        self.sheet = nil
    }
}

@MainActor
final class MergeFormModel: ObservableObject {
    @Published var title = ""
    @Published var checks: [MergeCheck] = []
    @Published var testsCommand = ""
    @Published var testsOutput = ""
    @Published var testsRunning = false
    @Published var removeWorktree = true
    /// Nil when Git did not say which ignored files are there.
    @Published var filesToDelete: [String]?
    @Published var alsoContains: String?
    /// Tabs in the worktree. Removing it closes them.
    @Published var openTabs: [String] = []
    /// The sheet is never taller than its window.
    @Published var maxHeight: CGFloat = 640

    var blocks: [MergeCheck] { checks.filter { $0.verdict == .block } }
    var passes: [MergeCheck] { checks.filter { $0.verdict == .pass } }
    /// Tests have their own part of the sheet, so they are not a warning card too.
    var warnings: [MergeCheck] { checks.filter { $0.verdict == .warn && $0.title != Self.testsTitle } }
    var testsCheck: MergeCheck? { checks.first { $0.title == Self.testsTitle } }
    var testsPassed: Bool { testsCheck?.verdict == .pass }
    var canMerge: Bool { MergeRule.canMerge(checks) && !testsRunning }

    /// The title that `MergeRule` gives to the check of the tests.
    private static let testsTitle = "Tests"
}
