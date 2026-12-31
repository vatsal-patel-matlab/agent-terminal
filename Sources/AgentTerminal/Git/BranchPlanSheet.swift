import AgentCore
import AppKit
import SwiftUI

@MainActor
final class BranchPlanModel: ObservableObject {
    let plan: BranchPlan
    /// The new name, or the target of the pull request.
    @Published var value: String
    /// Targets to choose from. Empty when a name is written.
    var targets: [String] = []
    /// Why this name cannot be used.
    var problem: (String) -> String? = { _ in nil }

    init(plan: BranchPlan, value: String) {
        self.plan = plan
        self.value = value
    }
}

/// Says what goes where before anything happens. Used for a commit to a new branch, a pull request and a move.
@MainActor
final class BranchPlanSheet {
    private var sheet: NSWindow?
    private weak var parent: NSWindow?

    func present(on window: NSWindow, model: BranchPlanModel, onGo: @escaping (String) -> Void) {
        close()
        parent = window
        let root = BranchPlanForm(
            model: model,
            onGo: { [weak self] in
                self?.close()
                onGo(model.value)
            },
            onCancel: { [weak self] in self?.close() }
        )
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: root))
        sheet.styleMask = [.titled]
        sheet.appearance = window.appearance
        self.sheet = sheet
        window.beginSheet(sheet)
    }

    private func close() {
        guard let sheet, let parent else { return }
        parent.endSheet(sheet)
        self.sheet = nil
    }
}

struct BranchPlanForm: View {
    @ObservedObject var model: BranchPlanModel
    let onGo: () -> Void
    let onCancel: () -> Void
    @FocusState private var writesName: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(model.plan.title)
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(Theme.text))
                .accessibilityAddTraits(.isHeader)
            way
            steps
            Text(problem ?? model.plan.note(model.value))
                .font(.system(size: 12))
                .foregroundStyle(Color(problem == nil ? Theme.mutedText : Theme.statusPermission))
                .fixedSize(horizontal: false, vertical: true)
            buttons
        }
        .padding(24)
        .frame(width: 520)
        .background(Color(Theme.raised))
        .onAppear { writesName = model.targets.isEmpty }
    }

    private var problem: String? { model.problem(model.value) }

    /// From, arrow, to.
    private var way: some View {
        HStack(spacing: 12) {
            place("From") {
                Text(model.plan.source).font(.system(size: 13, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    .help(model.plan.source)
            }
            Image(systemName: "arrow.right").foregroundStyle(Color(Theme.accentText)).accessibilityLabel("to")
            place(model.plan.destinationLabel) {
                if model.targets.isEmpty {
                    TextField("Name", text: $model.value)
                        .textFieldStyle(.plain).font(.system(size: 13, design: .monospaced))
                        .focused($writesName).accessibilityLabel(model.plan.destinationLabel)
                } else {
                    Picker("Into", selection: $model.value) {
                        ForEach(model.targets, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                }
            }
        }
    }

    private func place<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 11)).foregroundStyle(Color(Theme.mutedText))
            content().foregroundStyle(Color(Theme.text)).frame(height: 22)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(Theme.field))
        .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius))
        .overlay { RoundedRectangle(cornerRadius: Theme.paneRadius).strokeBorder(Color(Theme.hairline), lineWidth: 1) }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(model.plan.steps(model.value).enumerated()), id: \.offset) { index, text in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(Color(Theme.accentText))
                    Text(text).font(.system(size: 13)).foregroundStyle(Color(Theme.text)).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Spacer()
            Button("Cancel", action: onCancel)
                .buttonStyle(DashboardButtonStyle(kind: .quiet)).keyboardShortcut(.cancelAction)
            Button("\(model.plan.button)  ⌘↩", action: onGo)
                .buttonStyle(DashboardButtonStyle(kind: .accent)).keyboardShortcut(.return, modifiers: .command)
                .disabled(problem != nil).accessibilityLabel(model.plan.button)
        }
    }
}
