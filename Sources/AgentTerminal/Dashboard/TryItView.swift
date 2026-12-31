import AgentCore
import SwiftUI

/// Runs the work in a terminal, so the user can check it.
struct TryItView: View {
    @ObservedObject var model: DashboardModelView
    let folder: String
    let onRun: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Try it yourself").font(.system(size: 13, weight: .semibold))
            TextField("npm run dev", text: $model.tryCommand)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Color(Theme.window))
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .onSubmit(onRun)
                .accessibilityLabel("Command")
            Text("Runs in a new tab, in this agent's folder:\n\(folder)\nLeave it empty for just a terminal. The command is remembered for this project.")
                .font(.system(size: 12))
                .foregroundStyle(Color(Theme.mutedText))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(model.tryCommand.isEmpty ? "Open terminal" : "Run", action: onRun)
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
            }
        }
        .foregroundStyle(Color(Theme.text))
        .padding(16)
        .frame(width: 340)
    }
}
