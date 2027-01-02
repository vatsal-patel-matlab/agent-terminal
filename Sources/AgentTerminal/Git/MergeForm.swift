import AgentCore
import SwiftUI

/// The merge sheet: the answer on top, what to fix, the tests, and the buttons that never scroll away.
struct MergeForm: View {
    static let width: CGFloat = 560
    static let leastHeight: CGFloat = 320
    static let windowMargin: CGFloat = 24
    private static let edge: CGFloat = 20

    @ObservedObject var model: MergeFormModel
    let onRunTests: (String) -> Void
    let onStopTests: () -> Void
    let onOffer: (MergeOffer) -> Void
    let onReview: () -> Void
    let onMerge: (Bool) -> Void
    let onCancel: () -> Void
    @State private var headerHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(Self.edge).readHeight($headerHeight)
            Hairline()
            FittingScroll(maxHeight: model.maxHeight - headerHeight - footerHeight - 1) {
                VStack(alignment: .leading, spacing: 10) {
                    checks
                    MergeTestsArea(model: model, onRun: onRunTests, onStop: onStopTests).padding(.top, 10)
                }
                .padding(Self.edge)
            }
            VStack(spacing: 0) {
                Hairline()
                MergeRemovalChoice(model: model).padding(.horizontal, Self.edge).padding(.vertical, 14)
                Hairline()
                buttons.padding(.horizontal, Self.edge).padding(.vertical, 14)
            }
            .readHeight($footerHeight)
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(Theme.raised))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.title)
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(Theme.text))
                .lineLimit(2).truncationMode(.middle).help(model.title)
                .accessibilityAddTraits(.isHeader)
            Text("This happens on this Mac, in your project folder. Nothing is pushed.")
                .font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText))
            Label(verdict.text, systemImage: verdict.symbol)
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Color(verdict.color))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var verdict: (text: String, symbol: String, color: NSColor) {
        if !model.blocks.isEmpty {
            let things = model.blocks.count == 1 ? "1 thing" : "\(model.blocks.count) things"
            return ("\(things) to fix first", "exclamationmark.octagon.fill", Theme.statusFailed)
        }
        if model.testsRunning { return ("Tests are running", "hourglass", Theme.statusWorking) }
        return ("Ready to merge", "checkmark.circle.fill", Theme.statusDone)
    }

    @ViewBuilder private var checks: some View {
        ForEach(Array(model.blocks.enumerated()), id: \.offset) { _, check in
            MergeCheckCard(text: MergeCardText(check), isBlock: true, onOffer: onOffer)
        }
        if let extra = model.alsoContains {
            MergeCheckCard(
                text: MergeCardText(headline: extra, explanation: "Merging this branch brings that work in too."),
                isBlock: false, onOffer: onOffer
            )
        }
        ForEach(Array(model.warnings.enumerated()), id: \.offset) { _, check in
            MergeCheckCard(text: MergeCardText(check), isBlock: false, onOffer: onOffer)
        }
        if !model.passes.isEmpty { MergePassedChecks(checks: model.passes) }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button("Cancel", action: onCancel)
                .buttonStyle(DashboardButtonStyle(kind: .quiet)).keyboardShortcut(.cancelAction)
            Spacer()
            Button("See changes", action: onReview)
                .buttonStyle(DashboardButtonStyle(kind: .filled))
            Button { onMerge(model.removeWorktree) } label: {
                ButtonFace(title: MergeRule.buttonTitle(testsPassed: model.testsPassed), shortcut: "⌘↩")
            }
                .buttonStyle(DashboardButtonStyle(kind: .accent))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.canMerge)
                .help(model.canMerge ? "" : verdict.text)
                .accessibilityHint(model.canMerge ? "" : verdict.text)
        }
    }
}

/// As tall as its content, until that is too tall. Then it scrolls.
struct FittingScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            content.readHeight($contentHeight)
        }
        .bouncesOnlyWhenScrollable()
        .frame(height: max(0, min(contentHeight, maxHeight)))
    }
}

extension View {
    func readHeight(_ height: Binding<CGFloat>) -> some View {
        onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { height.wrappedValue = $0 })
    }
}
