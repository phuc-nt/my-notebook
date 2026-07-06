import XCTest
import RetrievalKit
import IngestKit
@testable import MyNotebook_macOS

/// Runs the eval harness over the real VN corpus with BM25-only retrieval (CLI-fast, no embedder).
/// Proves the corpus + harness + label spans are consistent end-to-end, and produces a recall@3
/// baseline the embedder benchmark (R2 phase 2) will improve on.
final class CorpusEvalTests: XCTestCase {

    private struct Corpus {
        let docs: [String: String]      // docID → fullText
        let queries: [EvalQuery]
    }

    private func loadCorpus() throws -> Corpus {
        let bundle = Bundle(for: CorpusEvalTests.self)
        guard let dir = bundle.url(forResource: "EvalCorpus", withExtension: nil) else {
            throw XCTSkip("EvalCorpus not bundled")
        }
        let docURL = dir.appendingPathComponent("doc-01-hanh-chinh.txt")
        let text = try String(contentsOf: docURL, encoding: .utf8)
        let qData = try Data(contentsOf: dir.appendingPathComponent("queries.json"))
        struct File: Decodable { let queries: [EvalQuery] }
        let queries = try JSONDecoder().decode(File.self, from: qData).queries
        return Corpus(docs: ["doc-01-hanh-chinh": text], queries: queries)
    }

    func testBM25RecallOnRealCorpus() throws {
        let corpus = try loadCorpus()

        // Chunk each doc; keep (docID, chunk span) so retrieved chunks map to RetrievedSpan.
        struct IndexedChunk { let doc: String; let start: Int; let end: Int; let text: String }
        var chunks: [IndexedChunk] = []
        let chunker = TextChunker(targetTokens: 60)   // small chunks so spans are discriminating
        for (doc, text) in corpus.docs {
            for span in chunker.chunk(text) {
                chunks.append(IndexedChunk(doc: doc, start: span.charStart, end: span.charEnd, text: span.text))
            }
        }
        XCTAssertGreaterThan(chunks.count, 3)

        // BM25 index over chunk texts.
        var bm25 = BM25Index(strategy: .unfolded)
        for c in chunks { bm25.add(c.text) }

        let metrics = RetrievalEvalHarness.evaluate(corpus.queries) { query in
            bm25.search(query.question, limit: 5).map { hit in
                let c = chunks[hit.index]
                return RetrievedSpan(doc: c.doc, charStart: c.start, charEnd: c.end)
            }
        }

        print("BM25 baseline: recall@3=\(metrics.recallAt3) recall@5=\(metrics.recallAt5) mrr=\(metrics.mrr) n=\(metrics.queryCount)")
        // Sanity: BM25 on VN admin text should get a meaningful fraction of factoid queries.
        XCTAssertEqual(metrics.queryCount, 12)   // 15 total − 3 refusal (q12/q13/q14)
        XCTAssertGreaterThan(metrics.recallAt3, 0.3, "BM25 recall@3 unexpectedly low — corpus/label mismatch?")
    }
}
