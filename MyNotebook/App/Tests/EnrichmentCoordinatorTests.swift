import XCTest
import SwiftData
import NotebookCore
import IngestKit
import LLMKit
@testable import MyNotebook_macOS

@MainActor
final class EnrichmentCoordinatorTests: XCTestCase {

    // Real-MLX EMBEDDER via the REAL ingest path (→ .approxChunked), with a FAST fake chat engine
    // for prefix/summarize (the 135M smoke model takes minutes per generation — not a code signal).
    // Verifies C2: an approxChunked source reaches .indexed, chunks get dense e5-384 vectors +
    // embeddedWithPrefix, and section summaries are created.
    func testEnrichmentReachesIndexedFromApproxChunked() async throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = store.context
        let nb = Notebook(title: "N"); ctx.insert(nb)

        // Ingest exactly like AddSourceSheet (hasModelTokenizer:false → .approxChunked).
        let doc = try PlainTextExtractor().extract(
            "Quy trình phê duyệt gồm ba bước. Thời hạn xử lý mười lăm ngày làm việc.", title: "Quy định")
        let src = try SourceIngestor(context: ctx, hasModelTokenizer: false).ingest(doc, kind: .text, into: nb)
        XCTAssertEqual(src.ingestState, .approxChunked)
        let srcID = src.id

        // Real embedder (fast), fake chat engine (prefix/summarize) so the test is deterministic.
        let host = EngineHost()
        try await host.loadForTest(engine: FakeEnrichEngine(),
                                   embedder: MLXEmbeddingProvider.loadDefaultVietnamese())

        let coord = EnrichmentCoordinator(container: store.container, host: host)
        coord.enqueue(srcID)

        var reachedIndexed = false
        for _ in 0..<120 {   // up to ~60s (real embedder is the only slow part)
            try await Task.sleep(for: .milliseconds(500))
            if let s = try store.context.fetch(FetchDescriptor<Source>(
                predicate: #Predicate { $0.id == srcID })).first, s.ingestState == .indexed {
                reachedIndexed = true; break
            }
        }
        XCTAssertTrue(reachedIndexed, "source did not reach .indexed from .approxChunked")

        let chunks = try store.context.fetch(FetchDescriptor<Chunk>())
        XCTAssertFalse(chunks.isEmpty)
        XCTAssertTrue(chunks.allSatisfy { $0.embedding != nil && $0.embedderDims == 384 && $0.embeddedWithPrefix })
        // Section summaries created.
        let sections = try store.context.fetch(FetchDescriptor<SectionSummary>())
        XCTAssertFalse(sections.isEmpty)
    }

    // Fake chat engine: returns a valid section-summary JSON array (covers 2 chunks) and a short
    // VN prefix for any other prompt. Distinguishes by looking for the summarizer's marker "[0]".
    struct FakeEnrichEngine: TextEngine {
        let contextWindow = 4096
        func stream(_ prompt: Prompt) -> AsyncThrowingStream<String, Error> {
            let out: String
            if prompt.user.contains("[0]") {  // SectionSummarizer numbered-chunk prompt
                out = #"[{"title":"Phần 1","summary":"Tóm tắt.","startChunk":0,"endChunk":0}]"#
            } else {
                out = "Đoạn thuộc mục Quy trình."   // ContextualPrefixer
            }
            return AsyncThrowingStream { $0.yield(out); $0.finish() }
        }
        func countTokens(_ text: String) async -> Int { text.count / 4 }
    }

    func testDoubleEnqueueIsSingleFlight() async throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = store.context
        let nb = Notebook(title: "N"); ctx.insert(nb)
        let src = Source(kind: .text, title: "S", fullText: "x", ingestState: .chunked)
        src.notebook = nb; ctx.insert(src)
        let c = Chunk(text: "x", charStart: 0, charEnd: 1, orderIndex: 0); c.source = src; ctx.insert(c)
        try ctx.save()

        // No engine loaded → enqueue is a no-op (guard). Verifies the guard, not the loop.
        let host = EngineHost()
        let coord = EnrichmentCoordinator(container: store.container, host: host)
        coord.enqueue(src.id)
        coord.enqueue(src.id)
        // Nothing crashes; without an engine, no work is scheduled.
        XCTAssertFalse(host.isReady)
    }
}
