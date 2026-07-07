import XCTest
import SwiftData
import RetrievalKit
import LLMKit
import NotebookCore
@testable import MyNotebook_macOS

/// End-to-end grounded-chat test with REAL MLX inference on M4 (Spike A path). Seeds a VN notebook,
/// builds the pipeline with a real small LLM + real embedder, and asserts the grounding + citation
/// contract. Semantic-quality gates live in Phase 9; this is the wiring smoke.
final class ChatPipelineE2ETests: XCTestCase {

    // Build an index + resolver from an in-memory store seeded with VN chunks.
    @MainActor
    private func seed() throws -> (ModelContext, HybridMemoryIndex, SwiftDataTargetResolver, Notebook) {
        let store = try NotebookStore(inMemory: true)
        let ctx = store.context
        let nb = Notebook(title: "Sổ tay hành chính"); ctx.insert(nb)
        let src = Source(kind: .text, title: "Quy định",
                         fullText: "Quy trình phê duyệt hồ sơ gồm ba bước. Thời hạn xử lý là mười lăm ngày làm việc.",
                         ingestState: .chunked)
        src.notebook = nb; ctx.insert(src)
        let c1 = Chunk(text: "Quy trình phê duyệt hồ sơ gồm ba bước.", charStart: 0, charEnd: 38, orderIndex: 0)
        c1.source = src; ctx.insert(c1)
        let c2 = Chunk(text: "Thời hạn xử lý là mười lăm ngày làm việc.", charStart: 39, charEnd: 80, orderIndex: 1)
        c2.source = src; ctx.insert(c2)
        try ctx.save()

        var index = HybridMemoryIndex()
        index.add([
            IndexEntry(chunkID: c1.id.uuidString, text: c1.text, embedding: nil, embedderID: nil),
            IndexEntry(chunkID: c2.id.uuidString, text: c2.text, embedding: nil, embedderID: nil),
        ], sourceID: src.id.uuidString)
        let resolver = SwiftDataTargetResolver(context: ctx, notebookID: nb.id)
        return (ctx, index, resolver, nb)
    }

    @MainActor
    func testResolverDoesNotLeakOtherNotebooksChunks() throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = store.context
        // Two notebooks, each with a chunk.
        let nbA = Notebook(title: "A"); ctx.insert(nbA)
        let srcA = Source(kind: .text, title: "sA", fullText: "bí mật A"); srcA.notebook = nbA; ctx.insert(srcA)
        let cA = Chunk(text: "bí mật A", charStart: 0, charEnd: 8, orderIndex: 0); cA.source = srcA; ctx.insert(cA)
        let nbB = Notebook(title: "B"); ctx.insert(nbB)
        let srcB = Source(kind: .text, title: "sB", fullText: "bí mật B"); srcB.notebook = nbB; ctx.insert(srcB)
        let cB = Chunk(text: "bí mật B", charStart: 0, charEnd: 8, orderIndex: 0); cB.source = srcB; ctx.insert(cB)
        try ctx.save()

        // Resolver scoped to notebook A must NOT resolve notebook B's chunk id.
        let resolver = SwiftDataTargetResolver(context: ctx, notebookID: nbA.id)
        XCTAssertNotNil(resolver.target(forChunkID: cA.id.uuidString, number: 1))
        XCTAssertNil(resolver.target(forChunkID: cB.id.uuidString, number: 1),
                     "resolver leaked another notebook's chunk")
    }

    @MainActor
    func testEmptyNotebookReplyWithoutModel() async throws {
        let store = try NotebookStore(inMemory: true)
        // Empty pipeline path doesn't need a model — hasSources:false short-circuits.
        let engine = FakeEcho()
        let idx = HybridMemoryIndex()
        let resolver = SwiftDataTargetResolver(context: store.context, notebookID: UUID())
        let svc = RetrievalService(llm: FakeRetrievalLLM(), embedder: nil, index: idx, resolver: resolver)
        let pipeline = ChatPipeline(retrieval: svc, engine: engine)
        let r = try await pipeline.run(question: "bất kỳ", hasSources: false)
        XCTAssertTrue(r.answer.contains("trống"))
        XCTAssertTrue(r.citations.isEmpty)
    }

    @MainActor
    func testGroundedAnswerHasValidCitations() async throws {
        let (_, index, resolver, _) = try seed()
        // Real MLX model (BM25-only retrieval — no embedder needed to prove the grounding wiring).
        let engine = try await MLXTextEngine(entry: ModelCatalog.smokeTestLLM, contextWindow: 2048)
        let svc = RetrievalService(llm: EngineRetrievalLLM(engine: engine), embedder: nil,
                                   index: index, resolver: resolver, maxChunks: 2, useReranker: false)
        let pipeline = ChatPipeline(retrieval: svc, engine: engine, language: .vi)

        let r = try await pipeline.run(question: "Quy trình phê duyệt gồm mấy bước?", hasSources: true)
        // WIRING assertions only (not model quality — the 135M smoke model routinely invents
        // markers). Prove the pipeline: non-empty answer; RESOLVED citations reference only offered
        // targets (1...2); and any out-of-range markers the model invented are correctly classified
        // as invalid (not silently resolved). We do NOT assert the tiny model avoids inventing
        // markers — that is a real-model quality property, gated in phase 5.
        XCTAssertFalse(r.answer.isEmpty)
        for c in r.citations { XCTAssertTrue((1...2).contains(c.number), "resolved a non-offered target") }
        XCTAssertTrue(r.invalidMarkers.allSatisfy { !(1...2).contains($0) },
                      "a valid target was misclassified as invalid")
    }
}

// MARK: - Fakes for the no-model paths

private struct FakeEcho: TextEngine {
    let contextWindow = 2048
    func stream(_ prompt: Prompt) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { c in c.yield(prompt.user); c.finish() }
    }
    func countTokens(_ text: String) async -> Int { text.count / 4 }
}

private struct FakeRetrievalLLM: RetrievalLLM {
    func classify(question: String) async throws -> String { #"{"kind":"factoid","depth":"brief","format":"prose"}"# }
    func expand(question: String, history: String?) async throws -> String { #"{"search_query":"\#(question)","hypothetical":""}"# }
    func rerank(question: String, candidates: [String]) async throws -> String? { nil }
}
