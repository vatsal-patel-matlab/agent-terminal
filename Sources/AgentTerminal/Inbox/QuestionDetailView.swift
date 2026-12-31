import AgentCore
import SwiftUI

struct QuestionDetailView: View {
    let requestID: UUID
    let form: QuestionForm
    @ObservedObject var model: InboxModel
    let actions: InboxActions

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Claude has a question").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(form.questions.enumerated()), id: \.offset) { index, question in
                        questionBlock(index, question)
                    }
                }
            }
            HStack {
                Button("Open tab", action: actions.openTab)
                    .buttonStyle(DashboardButtonStyle(kind: .quiet))
                Spacer()
                Button("Send", action: actions.sendAnswer)
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .disabled(!canSend)
            }
        }
        .padding(20)
        .onAppear(perform: ensureChoices)
    }

    private func questionBlock(_ index: Int, _ question: QuestionForm.Question) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let header = question.header {
                Text(header).font(.caption).foregroundStyle(.secondary)
            }
            Text(question.text)
            ForEach(Array(question.options.enumerated()), id: \.offset) { optionIndex, option in
                optionRow(index, optionIndex, option, several: question.allowsSeveral)
            }
            Toggle("Other", isOn: otherBinding(index))
            if choice(index).other != nil {
                TextField("Your answer", text: otherText(index))
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private func optionRow(
        _ question: Int, _ option: Int, _ item: QuestionForm.Option, several: Bool
    ) -> some View {
        let picked = choice(question).picked.contains(option)
        return Button {
            toggle(question, option, several: several)
        } label: {
            HStack(alignment: .top) {
                Image(systemName: several ? (picked ? "checkmark.square" : "square") : (picked ? "largecircle.fill.circle" : "circle"))
                VStack(alignment: .leading) {
                    Text(item.label)
                    if let description = item.description {
                        Text(description).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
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
