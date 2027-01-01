import AgentCore
import SwiftUI

struct QuestionDetailView: View {
    static let symbol = "questionmark"

    let requestID: UUID
    let place: String
    let form: QuestionForm
    @ObservedObject var model: InboxModel
    let actions: InboxActions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Tile(symbol: Self.symbol, tint: Theme.statusQuestion)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Has a question").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(Theme.text))
                    Text(place).font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText)).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(form.questions.enumerated()), id: \.offset) { index, question in
                questionBlock(index, question)
            }
            HStack(spacing: 8) {
                Button(action: actions.sendAnswer) { ButtonFace(title: "Send answer", shortcut: "⌘↩") }
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .disabled(!canSend)
                Spacer(minLength: 0)
                Button(action: actions.openTab) { ButtonFace(title: "Terminal", symbol: "arrow.up.right", shortcut: "⌘O") }
                    .buttonStyle(DashboardButtonStyle(kind: .quiet))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(border: Theme.statusQuestion.withAlphaComponent(0.35))
        .onAppear(perform: ensureChoices)
    }

    private func questionBlock(_ index: Int, _ question: QuestionForm.Question) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let header = question.header {
                Text(header).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(Theme.statusQuestion))
            }
            Text(question.text)
                .font(.system(size: 14, weight: .medium)).foregroundStyle(Color(Theme.text))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
            ForEach(Array(question.options.enumerated()), id: \.offset) { optionIndex, option in
                optionRow(
                    option.label, option.description, isPicked: choice(index).picked.contains(optionIndex),
                    several: question.allowsSeveral
                ) { toggle(index, optionIndex, several: question.allowsSeveral) }
            }
            let writes = otherBinding(index)
            optionRow("Something else", nil, isPicked: writes.wrappedValue, several: question.allowsSeveral) { writes.wrappedValue.toggle() }
            if writes.wrappedValue {
                TextField("Your answer", text: otherText(index))
                    .font(.system(size: 13))
                    .inputFace()
            }
        }
    }

    private func optionRow(
        _ title: String, _ description: String?, isPicked: Bool, several: Bool, onPick: @escaping () -> Void
    ) -> some View {
        Button(action: onPick) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: several ? (isPicked ? "checkmark.square.fill" : "square") : (isPicked ? "largecircle.fill.circle" : "circle"))
                    .foregroundStyle(Color(isPicked ? Theme.accentText : Theme.mutedText))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13)).foregroundStyle(Color(Theme.text))
                    if let description {
                        Text(description).font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                isPicked ? Color(Theme.accent).opacity(0.18) : Color(Theme.field),
                in: RoundedRectangle(cornerRadius: Theme.controlRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .strokeBorder(Color(isPicked ? Theme.accentText : Theme.hairline).opacity(isPicked ? 0.6 : 1))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private var canSend: Bool {
        form.answeredInput(choices) != nil
    }

    private var choices: [QuestionForm.Choice] {
        model.choices[requestID] ?? Array(repeating: QuestionForm.Choice(), count: form.questions.count)
    }

    private func choice(_ index: Int) -> QuestionForm.Choice {
        let list = choices
        return list.indices.contains(index) ? list[index] : QuestionForm.Choice()
    }

    private func ensureChoices() {
        if model.choices[requestID] == nil {
            model.choices[requestID] = Array(repeating: QuestionForm.Choice(), count: form.questions.count)
        }
    }

    private func toggle(_ question: Int, _ option: Int, several: Bool) {
        ensureChoices()
        var list = choices
        var current = list[question]
        if several {
            if current.picked.contains(option) { current.picked.remove(option) } else { current.picked.insert(option) }
        } else {
            current.picked = [option]
            current.other = nil
        }
        list[question] = current
        model.choices[requestID] = list
    }

    private func otherBinding(_ index: Int) -> Binding<Bool> {
        Binding(
            get: { choice(index).other != nil },
            set: { on in
                ensureChoices()
                var list = choices
                var current = list[index]
                current.other = on ? (current.other ?? "") : nil
                if on, !form.questions[index].allowsSeveral { current.picked = [] }
                list[index] = current
                model.choices[requestID] = list
            }
        )
    }

    private func otherText(_ index: Int) -> Binding<String> {
        Binding(
            get: { choice(index).other ?? "" },
            set: { text in
                ensureChoices()
                var list = choices
                var current = list[index]
                current.other = text
                list[index] = current
                model.choices[requestID] = list
            }
        )
    }
}
