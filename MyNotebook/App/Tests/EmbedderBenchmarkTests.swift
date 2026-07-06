import XCTest
import RetrievalKit
import IngestKit
import LLMKit
@testable import MyNotebook_macOS

/// Spike B: benchmark dense (real embedder) vs BM25 vs hybrid on the VN corpus, using the eval
/// harness. Runs the current default embedder (multilingual-e5-small); bge-m3 / qwen3-embedding
/// are large downloads left as a follow-up (documented). Emits a metric table to the log.
final class EmbedderBenchmarkTests: XCTestCase {

    private struct IndexedChunk { let doc: String; let start: Int; let end: Int; let text: String; var vec: [Float]? }

    func testEmbedderBenchmarkE5Small() async throws {
        // Load corpus.
        let bundle = Bundle(for: EmbedderBenchmarkTests.self)
        guard let dir = bundle.url(forResource: "EvalCorpus", withExtension: nil) else { throw XCTSkip("no corpus") }
        let text = try String(contentsOf: dir.appendingPathComponent("doc-01-hanh-chinh.txt"), encoding: .utf8)
        struct File: Decodable { let queries: [EvalQuery] }
        let queries = try JSONDecoder().decode(File.self,
            from: Data(contentsOf: dir.appendingPathComponent("queries.json"))).queries

        // Chunk.
        var chunks: [IndexedChunk] = []
        let chunker = TextChunker(targetTokens: 60)
        for span in chunker.chunk(text) {
            chunks.append(IndexedChunk(doc: "doc-01-hanh-chinh", start: span.charStart, end: span.charEnd, text: span.text, vec: nil))
        }

        // Real embedder (e5-small, 384-dim). Time chunk embedding.
        let embedder = try await MLXEmbeddingProvider.loadDefaultVietnamese()
        let t0 = Date()
        let vectors = try await embedder.embed(chunks.map(\.text))
        let embedMs = Date().timeIntervalSince(t0) * 1000 / Double(max(1, chunks.count))
        for i in chunks.indices { chunks[i].vec = vectors[i] }

        // Pre-embed all query vectors ONCE so the harness closures stay synchronous.
        let queryVecs = try await embedder.embed(queries.map(\.question))
        var qVecByID: [String: [Float]] = [:]
        for (q, v) in zip(queries, queryVecs) { qVecByID[q.id] = v }

        var bm25 = BM25Index(strategy: .unfolded)
        for c in chunks { bm25.add(c.text) }

        func span(_ i: Int) -> RetrievedSpan { RetrievedSpan(doc: chunks[i].doc, charStart: chunks[i].start, charEnd: chunks[i].end) }
        func denseRanked(_ q: EvalQuery, limit: Int) -> [Int] {
            guard let qv = qVecByID[q.id] else { return [] }
            return chunks.indices.compactMap { i in chunks[i].vec.map { (i, CosineSimilarity.score(qv, $0)) } }
                .sorted { $0.1 > $1.1 }.prefix(limit).map { $0.0 }
        }

        let dense = RetrievalEvalHarness.evaluate(queries) { q in denseRanked(q, limit: 5).map(span) }
        let sparse = RetrievalEvalHarness.evaluate(queries) { q in bm25.search(q.question, limit: 5).map { span($0.index) } }
        let hybrid = RetrievalEvalHarness.evaluate(queries) { q in
            let fused = RankFusion.rrf([denseRanked(q, limit: 10), bm25.search(q.question, limit: 10).map(\.index)], limit: 5)
            return fused.map(span)
        }

        print("=== EMBEDDER BENCHMARK (e5-small, \(chunks.count) chunks, \(String(format: "%.0f", embedMs))ms/chunk) ===")
        print("SPARSE (BM25): recall@3=\(sparse.recallAt3) mrr=\(sparse.mrr)")
        print("DENSE  (e5):   recall@3=\(dense.recallAt3) mrr=\(dense.mrr)")
        print("HYBRID (RRF):  recall@3=\(hybrid.recallAt3) mrr=\(hybrid.mrr)")

        // Assertions: dense produces finite results; hybrid ≥ max(dense, sparse) recall@3
        // (fusion should never be worse than its best arm on this metric in practice).
        XCTAssertGreaterThan(dense.recallAt3, 0.0)
        XCTAssertGreaterThanOrEqual(hybrid.recallAt3, max(dense.recallAt3, sparse.recallAt3) - 0.01)
        XCTAssertGreaterThanOrEqual(dense.recallAt3, 0.7, "e5-small below the 0.7 Spike-B floor on this corpus")
    }
}
