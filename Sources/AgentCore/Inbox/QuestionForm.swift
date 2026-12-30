import Foundation

/// The questions of one request, and the answers that Claude accepts for them.
public struct QuestionForm: Equatable, Sendable {
    public struct Option: Equatable, Sendable {
        public let label: String
        public let description: String?
    }

    public struct Question: Equatable, Sendable {
        public let text: String
        public let header: String?
        public let options: [Option]
        public let allowsSeveral: Bool
    }

    public struct Choice: Equatable, Sendable {
        public var picked: Set<Int>
        /// The typed text when "Other" is chosen.
        public var other: String?

        public init(picked: Set<Int> = [], other: String? = nil) {
            self.picked = picked
            self.other = other
        }
    }

    public let questions: [Question]
    /// The original request. Claude wants every field back, also the ones we do not know.
    private let input: Data

    /// Fails for anything that cannot be shown and answered without doubt.
    public init?(input: Any?) {
        guard let input = input as? [String: Any], let list = input["questions"] as? [Any],
              (1 ... 4).contains(list.count),
              let data = try? JSONSerialization.data(withJSONObject: input)
        else { return nil }
        let questions = list.compactMap(Self.question)
        guard questions.count == list.count, Set(questions.map(\.text)).count == list.count else { return nil }
        self.questions = questions
        self.input = data
    }

    /// The original input with the answers added, or nil when an answer is missing.
    public func answeredInput(_ choices: [Choice]) -> [String: Any]? {
        guard choices.count == questions.count,
              var input = try? JSONSerialization.jsonObject(with: input) as? [String: Any]
        else { return nil }
        var answers: [String: String] = [:]
        for (question, choice) in zip(questions, choices) {
            guard let answer = Self.answer(question, choice) else { return nil }
            answers[question.text] = answer
        }
        input["answers"] = answers
        return input
    }

    private static func answer(_ question: Question, _ choice: Choice) -> String? {
        guard choice.picked.allSatisfy(question.options.indices.contains) else { return nil }
        var texts = choice.picked.sorted().map { question.options[$0].label }
        if let other = choice.other {
            guard !isBlank(other) else { return nil }
            texts.append(other)
        }
        guard !texts.isEmpty, question.allowsSeveral || texts.count == 1 else { return nil }
        return texts.joined(separator: ", ")
    }

    private static func question(_ raw: Any) -> Question? {
        guard let raw = raw as? [String: Any], let text = raw["question"] as? String, !isBlank(text),
              let list = raw["options"] as? [Any], !list.isEmpty,
              isMissing(raw["header"]) || raw["header"] is String,
              isMissing(raw["multiSelect"]) || raw["multiSelect"] is Bool
        else { return nil }
        let options = list.compactMap(option)
        guard options.count == list.count, Set(options.map(\.label)).count == list.count else { return nil }
        return Question(
            text: text, header: raw["header"] as? String, options: options,
            allowsSeveral: raw["multiSelect"] as? Bool ?? false
        )
    }

    private static func option(_ raw: Any) -> Option? {
        guard let raw = raw as? [String: Any], let label = raw["label"] as? String, !isBlank(label),
              isMissing(raw["description"]) || raw["description"] is String
        else { return nil }
        return Option(label: label, description: raw["description"] as? String)
    }

    private static func isMissing(_ value: Any?) -> Bool {
        value == nil || value is NSNull
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
