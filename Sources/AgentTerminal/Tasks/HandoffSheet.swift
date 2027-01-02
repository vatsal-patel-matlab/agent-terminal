import AgentCore
import AppKit
import SwiftUI

struct HandoffDestination: Equatable, Identifiable {
    var id: String
    var title: String
}

struct HandoffDraft: Equatable {
    var destinationID: String
    var text: String
}

/// Handoff sheet. Shows the parts that are switched on, and sends exactly the text it shows.
@MainActor
final class HandoffSheet: NSObject {
    private var sheet: NSWindow?
    private weak var parent: NSWindow?
    private var model = HandoffFormModel()

    func present(
        on window: NSWindow,
        agentName: String,
        destinations: [HandoffDestination],
        uncommitted: Bool,
        canAskSummary: Bool,
        parts: HandoffParts,
        onHandOff: @escaping (HandoffDraft) -> Void,
        onAskSummary: @escaping () -> Void,
        onAskCommit: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        close()
        parent = window
        model = HandoffFormModel()
        model.agentName = agentName
        model.destinations = destinations
        model.destinationID = destinations.first?.id ?? ""
        model.uncommitted = uncommitted
        model.canAskSummary = canAskSummary
        model.memory = HandoffMemory(parts: parts)
        model.rebuild()
        let root = HandoffForm(
            model: model,
            onHandOff: { [weak self] draft in
                self?.close()
                onHandOff(draft)
            },
            onAskSummary: { [weak self] in
                self?.model.memory.askForSummary()
                onAskSummary()
            },
            onAskCommit: onAskCommit,
            onCancel: { [weak self] in
                self?.close()
                onCancel()
            }
        )
        let sheet = NSWindow(contentViewController: NSHostingController(rootView: root))
        sheet.styleMask = [.titled]
        ThemedWindows.add(sheet)
        self.sheet = sheet
        window.beginSheet(sheet)
    }

    /// The next Stop of the agent answers "Ask the agent for a summary".
    func agentStopped(lastMessage: String) {
        guard sheet != nil, model.memory.waitingForSummary else { return }
        model.memory.applyStop(lastMessage: lastMessage)
        model.rebuild()
    }

    func close() {
        guard let sheet, let parent else { return }
        parent.endSheet(sheet)
        self.sheet = nil
    }
}

@MainActor
final class HandoffFormModel: ObservableObject {
    @Published var agentName = ""
    @Published var destinations: [HandoffDestination] = []
    @Published var destinationID = ""
    @Published var memory = HandoffMemory(parts: HandoffParts())
    /// Why there is no text, such as too many characters.
    @Published var problem: String?
    @Published var uncommitted = false
    @Published var canAskSummary = false
    @Published var text = ""

    func rebuild() {
        switch HandoffText.build(memory.parts) {
        case .ready(let built):
            text = built
            problem = nil
        case .refused(let reason):
            text = ""
            problem = reason
        }
    }
}

private struct HandoffForm: View {
    @ObservedObject var model: HandoffFormModel
    let onHandOff: (HandoffDraft) -> Void
    let onAskSummary: () -> Void
    let onAskCommit: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetTitle(symbol: DashboardAction.handOff.symbol, title: "Hand off \(model.agentName)")
                .padding(.bottom, 14)
            field("To") {
                Picker("To", selection: $model.destinationID) {
                    ForEach(model.destinations) { item in
                        Text(item.title).tag(item.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
            field("Include") {
                HStack(spacing: 16) {
                    Toggle("Task", isOn: part(\.includeTask))
                    Toggle("Summary", isOn: part(\.includeSummary))
                    Toggle(filesLabel, isOn: part(\.includeChangedFiles))
                    Toggle("Branch", isOn: part(\.includeBranch))
                }
                .toggleStyle(.checkbox)
                .font(.system(size: 13))
            }
            .padding(.bottom, 12)
            TextEditor(text: $model.text)
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: Theme.text))
                .scrollContentBackground(.hidden)
                .padding(12)
                .frame(height: 210)
                .background(Color(nsColor: Theme.window))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).stroke(Color(nsColor: Theme.hairline)))
                .accessibilityLabel("Message")
            if model.uncommitted {
                HStack(spacing: 8) {
                    Text("Uncommitted work would be missing.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(nsColor: Theme.statusPermission))
                    Button("Ask to commit", action: onAskCommit)
                        .buttonStyle(DashboardButtonStyle(kind: .quiet))
                }
                .padding(.top, 8)
            }
            // Why there is nothing to send takes the place of the hint, so the sheet does not jump.
            Text(blocked ?? "This is exactly what the other agent gets. You can change it.")
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: blocked == nil ? Theme.mutedText : Theme.statusPermission))
                .padding(.top, 6)
                .padding(.bottom, 18)
            HStack(spacing: 8) {
                Button("Cancel", action: onCancel)
                    .buttonStyle(DashboardButtonStyle(kind: .quiet))
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if model.canAskSummary {
                    Button("Ask the agent for a summary", action: onAskSummary)
                        .buttonStyle(DashboardButtonStyle(kind: .filled))
                }
                Button(action: submit) { ButtonFace(title: "Hand off", shortcut: "⌘↩") }
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(blocked != nil)
                    .help(blocked ?? "")
                    .accessibilityHint(blocked ?? "")
            }
        }
        .padding(22)
        .frame(width: 560)
        .background(Color(nsColor: Theme.raised))
    }

    /// Why there is nothing to send.
    private var blocked: String? {
        guard model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return model.problem ?? "The message is empty. Write it, or tick a part to include."
    }

    private var filesLabel: String {
        let count = model.memory.parts.changedFiles.count
        return count == 1 ? "1 changed file" : "\(count) changed files"
    }

    private func field(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 0) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: Theme.mutedText))
                .frame(width: 104, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
        .frame(minHeight: 34)
    }

    private func part(_ key: WritableKeyPath<HandoffParts, Bool>) -> Binding<Bool> {
        Binding(get: { model.memory.parts[keyPath: key] }, set: { on in
            model.memory.parts[keyPath: key] = on
            model.rebuild()
        })
    }

    private func submit() {
        let text = model.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        onHandOff(HandoffDraft(destinationID: model.destinationID, text: model.text))
    }
}
