import Foundation

/// A generated multiple-choice quiz. Schema `v1`. Matches StudentUtils §7 contract.
public struct QuizPayload: Codable, Equatable, Sendable {
    public var title: String
    public var questions: [QuizQuestion]
    public init(title: String, questions: [QuizQuestion]) {
        self.title = title
        self.questions = questions
    }
}

public struct QuizQuestion: Codable, Equatable, Sendable {
    public var prompt: String
    public var options: [String]
    public var correctIndex: Int
    public var explanation: String
    public init(prompt: String, options: [String], correctIndex: Int, explanation: String) {
        self.prompt = prompt
        self.options = options
        self.correctIndex = correctIndex
        self.explanation = explanation
    }
}

public enum QuizDifficulty: String, Sendable, CaseIterable { case easy, medium, hard }

/// Validates a decoded quiz against the §7 content rules. Returns validation errors (empty = ok);
/// generators feed these back to the model for a single repair pass.
public enum QuizValidator {
    public static func validate(_ q: QuizPayload) -> [String] {
        var errors: [String] = []
        if q.title.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("title is empty") }
        if q.questions.isEmpty { errors.append("no questions") }
        for (i, question) in q.questions.enumerated() {
            if question.prompt.trimmingCharacters(in: .whitespaces).isEmpty {
                errors.append("question \(i): empty prompt")
            }
            if question.options.count != 4 {
                errors.append("question \(i): must have exactly 4 options, got \(question.options.count)")
            }
            if !(0..<max(1, question.options.count)).contains(question.correctIndex) {
                errors.append("question \(i): correctIndex \(question.correctIndex) out of range")
            }
            if question.options.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                errors.append("question \(i): has an empty option")
            }
            if Set(question.options).count != question.options.count {
                errors.append("question \(i): duplicate options")
            }
        }
        return errors
    }
}
