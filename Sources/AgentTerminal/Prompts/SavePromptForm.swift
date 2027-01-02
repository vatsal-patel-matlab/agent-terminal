import AgentCore
import SwiftUI

/// Asks for the name and the text of a prompt.
struct SavePromptForm: View {
    let takenNames: Set<String>
    let onSave: (SavedPrompt) -> Void
    let onCancel: () -> Void
    @State private var name = ""
    @State private var text = ""

    private var prompt: SavedPrompt {
        SavedPrompt(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            text: text.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
    private var blocked: String? {
        if prompt.name.isEmpty { return "Give it a name." }
        return prompt.text.isEmpty ? "Write the prompt." : nil
    }
    private var replaces: Bool { takenNames.contains(prompt.name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetTitle(symbol: "square.and.pencil", title: "Save Prompt")
            TextField("Name, such as Review my changes", text: $name)
                .inputFace()
                .accessibilityLabel("Name of the prompt")
            PromptField(text: $text, onSubmit: save, onEscape: onCancel)
            if replaces {
                Text("This replaces the prompt that has this name now.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: Theme.statusPermission))
            }
            HStack {
                Button("Cancel", action: onCancel)
                    .buttonStyle(DashboardButtonStyle(kind: .quiet))
                    .keyboardShortcut(.cancelAction)
                Spacer()
                BlockedReason(text: blocked)
                Button(action: save) { ButtonFace(title: replaces ? "Replace" : "Save", shortcut: "↩") }
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .keyboardShortcut(.defaultAction)
                    .disabled(blocked != nil)
            }
        }
        .foregroundStyle(Color(nsColor: Theme.text))
        .padding(22)
        .frame(width: 480)
        .background(Color(nsColor: Theme.raised))
    }

    private func save() {
        if blocked == nil { onSave(prompt) }
    }
}
