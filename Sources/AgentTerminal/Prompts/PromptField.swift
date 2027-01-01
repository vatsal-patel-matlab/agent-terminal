import SwiftUI

/// The text of a prompt in a sheet. Return makes a new line, Cmd+Return submits.
struct PromptField: View {
    private static let height: CGFloat = 110

    @Binding var text: String
    var takesFocus = false
    let onSubmit: () -> Void
    let onEscape: () -> Void
    @State private var focusRequests = 0

    var body: some View {
        SubmitTextField(
            text: $text, label: "Prompt", focusRequests: focusRequests, onSubmit: onSubmit, onEscape: onEscape
        )
        .frame(height: Self.height)
        .background(Color(Theme.window), in: RoundedRectangle(cornerRadius: Theme.controlRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Color(Theme.hairline)))
        .onAppear { if takesFocus { focusRequests += 1 } }
    }
}
