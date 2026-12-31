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
                 filesToDelete: [String]?, alsoContains: String? = nil, actions: Actions) {
        close()
        parent = window
        model = MergeFormModel()
        model.title = title
        model.checks = checks
        model.testsCommand = testsCommand
        model.filesToDelete = filesToDelete
        model.alsoContains = alsoContains
        model.removeWorktree = filesToDelete != nil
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
}

private struct MergeForm: View {
    @ObservedObject var model: MergeFormModel
    let onRunTests: (String) -> Void
    let onStopTests: () -> Void
    let onOffer: (MergeOffer) -> Void
    let onReview: () -> Void
    let onMerge: (Bool) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(nsColor: Theme.text))
            if let extra = model.alsoContains {
                Text(extra).font(.system(size: 12)).foregroundStyle(Color(nsColor: Theme.statusPermission))
            }
            ForEach(Array(model.checks.enumerated()), id: \.offset) { _, check in
                checkRow(check)
            }
            HStack {
                Text("Tests").font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.mutedText)).frame(width: 44, alignment: .leading)
                TextField("command", text: $model.testsCommand)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                if model.testsRunning {
                    Button("Stop", action: onStopTests)
                } else {
                    Button("Run") { onRunTests(model.testsCommand) }
                        .disabled(model.testsCommand.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if !model.testsOutput.isEmpty {
                ScrollView {
                    Text(model.testsOutput)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(nsColor: Theme.mutedText))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 80)
            }
            Toggle("Remove worktree and branch", isOn: $model.removeWorktree)
                .font(.system(size: 11))
                .toggleStyle(.checkbox)
                .disabled(model.filesToDelete == nil)
            if model.removeWorktree, let files = model.filesToDelete, !files.isEmpty {
                Text(RemovalRule.ignoredWarning(files))
                    .font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.statusPermission))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            HStack {
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button("Review", action: onReview)
                Button(mergeTitle) { onMerge(model.removeWorktree) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!MergeRule.canMerge(model.checks) || model.testsRunning)
                    .tint(Color(nsColor: Theme.accent))
            }
        }
        .padding(20)
        .frame(width: 520)
        .frame(minHeight: 480)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: Theme.window))
    }

    private var testsPassed: Bool {
        model.checks.contains { $0.title.localizedCaseInsensitiveContains("test") && $0.verdict == .pass }
    }

    private var mergeTitle: String {
        MergeRule.buttonTitle(testsPassed: testsPassed)
    }

    private func checkRow(_ check: MergeCheck) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(icon(check.verdict))  \(word(check.verdict))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(nsColor: color(check.verdict)))
                    .frame(width: 72, alignment: .leading)
                Text(check.title).font(.system(size: 12)).foregroundStyle(Color(nsColor: Theme.text))
                Spacer()
                Text(check.detail).font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.mutedText))
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(word(check.verdict)), \(check.title), \(check.detail)")
            if let offer = check.offer {
                Button(offer.title) { onOffer(offer) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: Theme.accent))
            }
        }
    }

    private func icon(_ verdict: MergeCheck.Verdict) -> String {
        switch verdict {
        case .pass: return "✓"
        case .warn: return "–"
        case .block: return "⚠"
        }
    }

    private func word(_ verdict: MergeCheck.Verdict) -> String {
        switch verdict {
        case .pass: return "Pass"
        case .warn: return "Note"
        case .block: return "Blocked"
        }
    }

    private func color(_ verdict: MergeCheck.Verdict) -> NSColor {
        switch verdict {
        case .pass: return Theme.mutedText
        case .warn: return Theme.statusPermission
        case .block: return Theme.statusFailed
        }
    }
}
