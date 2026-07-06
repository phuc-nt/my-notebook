import Foundation

/// Generated flashcards. Schema `v1`.
public struct FlashcardsPayload: Codable, Equatable, Sendable {
    public var cards: [Flashcard]
    public init(cards: [Flashcard]) { self.cards = cards }
}

public struct Flashcard: Codable, Equatable, Sendable {
    public var question: String
    public var answer: String
    public init(question: String, answer: String) {
        self.question = question
        self.answer = answer
    }
}

public enum FlashcardsValidator {
    public static func validate(_ p: FlashcardsPayload) -> [String] {
        var errors: [String] = []
        if p.cards.isEmpty { errors.append("no cards") }
        for (i, c) in p.cards.enumerated() {
            if c.question.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("card \(i): empty question") }
            if c.answer.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("card \(i): empty answer") }
        }
        return errors
    }
}
