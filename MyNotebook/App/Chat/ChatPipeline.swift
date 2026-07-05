import Foundation
import SwiftData
import RetrievalKit
import LLMKit
import NotebookCore

/// Progress states surfaced to the UI during a chat turn (VN-first).
public enum ChatProgress: Equatable, Sendable {
    case understanding   // "Đang hiểu câu hỏi…"
    case searching       // "Đang tìm trong nguồn…"
    case reading         // "Đang đọc tài liệu…"
    case writing         // "Đang viết câu trả lời…"

    public var vietnamese: String {
        switch self {
        case .understanding: return "Đang hiểu câu hỏi…"
        case .searching: return "Đang tìm trong nguồn…"
        case .reading: return "Đang đọc tài liệu…"
        case .writing: return "Đang viết câu trả lời…"
        }
    }
}

/// A streamed chat turn: incremental answer text plus, at the end, the resolved citations.
public struct ChatTurnResult: Sendable {
    public let answer: String
    public let citations: [(number: Int, targetKind: CitationTargetKind, targetID: String)]
    public let invalidMarkers: [Int]
}

/// Orchestrates one grounded chat turn end-to-end: retrieve → prompt → stream → parse citations.
/// Emits progress via the `onProgress` callback. Empty-notebook and no-hit cases short-circuit to
/// the localized empty/refusal replies without calling the model.
public struct ChatPipeline: Sendable {
    private let retrieval: RetrievalService
    private let engine: any TextEngine
    private let promptBuilder: AnswerPromptBuilder

    public init(retrieval: RetrievalService, engine: any TextEngine, language: AnswerPromptBuilder.Language = .vi) {
        self.retrieval = retrieval
        self.engine = engine
        self.promptBuilder = AnswerPromptBuilder(language: language)
    }

    /// Run a turn. `hasSources` lets the caller short-circuit the empty-notebook reply. The stream
    /// callback receives incremental answer chunks; the returned result carries the final citations.
    public func run(question: String, hasSources: Bool, history: String? = nil,
                    onProgress: @Sendable (ChatProgress) -> Void = { _ in },
                    onChunk: @Sendable (String) -> Void = { _ in }) async throws -> ChatTurnResult {
        guard hasSources else {
            let reply = promptBuilder.emptyNotebookReply
            onChunk(reply)
            return ChatTurnResult(answer: reply, citations: [], invalidMarkers: [])
        }

        onProgress(.understanding)
        onProgress(.searching)
        let result = await retrieval.retrieve(question: question, history: history)

        // No retrievable targets → refuse without burning a generation.
        guard !result.targets.isEmpty else {
            let reply = promptBuilder.refusalPhrase
            onChunk(reply)
            return ChatTurnResult(answer: reply, citations: [], invalidMarkers: [])
        }

        onProgress(.reading)
        let prompt = promptBuilder.build(question: question, result: result)

        onProgress(.writing)
        var answer = ""
        for try await chunk in engine.stream(prompt) {
            answer += chunk
            onChunk(chunk)
        }

        // Parse + resolve citations against the offered targets.
        let parsed = CitationParser.parse(answer, targets: result.targets)
        let citations = parsed.citations.map { c -> (Int, CitationTargetKind, String) in
            switch c.target {
            case .chunk(let id, _, _, _, _): return (c.number, .chunk, id)
            case .section(let id, _, _, _, _): return (c.number, .section, id)
            }
        }
        return ChatTurnResult(
            answer: answer,
            citations: citations.map { (number: $0.0, targetKind: $0.1, targetID: $0.2) },
            invalidMarkers: parsed.invalidNumbers
        )
    }
}
