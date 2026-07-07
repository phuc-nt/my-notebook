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
        // Per-turn unguessable nonce for the source-content fence (prevents poisoned source text
        // from forging the delimiter).
        let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
        let prompt = promptBuilder.build(question: question, result: result, nonce: String(nonce))

        onProgress(.writing)
        var answer = ""
        for try await chunk in engine.stream(prompt) {
            try Task.checkCancellation()   // deterministic cancellation independent of engine
            answer += chunk
            onChunk(chunk)
        }

        // Parse + resolve citations against the offered targets — but only over the ANSWER body,
        // excluding any <think>…</think> reasoning block (Qwen3-class models emit one; markers or
        // stray text inside it must not count). `citations` here is the unique "sources used"
        // summary (deduped by marker number); the renderer uses CitationParser .markers(in:)
        // separately to make each per-occurrence marker span tappable.
        let parsed = CitationParser.parse(ReasoningSplitter.answerBody(answer), targets: result.targets)
        var seen = Set<Int>()
        var citations: [(number: Int, targetKind: CitationTargetKind, targetID: String)] = []
        for c in parsed.citations where !seen.contains(c.number) {
            seen.insert(c.number)
            switch c.target {
            case .chunk(let id, _, _, _, _): citations.append((c.number, .chunk, id))
            case .section(let id, _, _, _, _): citations.append((c.number, .section, id))
            }
        }
        return ChatTurnResult(answer: answer, citations: citations, invalidMarkers: parsed.invalidNumbers)
    }
}
