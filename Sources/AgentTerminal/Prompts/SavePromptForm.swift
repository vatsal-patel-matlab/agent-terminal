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
    private var maySave: Bool { !prompt.name.isEmpty && !prompt.text.isEmpty }
    private var replaces: Bool { takenNames.contains(prompt.name) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Save Prompt")
                .font(.system(size: 16, weight: .semibold))
            TextField("Name, such as Review my changes", text: $name)
                .textFieldStyle(.roundedBorder)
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
                Button(replaces ? "Replace" : "Save", action: save)
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!maySave)
            }
        }
        .foregroundStyle(Color(nsColor: Theme.text))
        .padding(22)
        .frame(width: 480)
        .background(Color(nsColor: Theme.raised))
    }

    private func save() {
        if maySave { onSave(prompt) }
    }
}
