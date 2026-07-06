import XCTest
import SwiftData
import RetrievalKit
import IngestKit
import LLMKit
import NotebookCore
@testable import MyNotebook_macOS

/// GATE_MODEL-parameterized real-model quality gate (Track A p5). Runs the FROZEN VN corpus
/// (doc-01 + queries.json) through the REAL chat pipeline with a catalog model and scores, per
/// query, whether the model refused when it should and grounded (produced a valid citation) when
/// it should. Emits machine-greppable per-query + summary lines for the overnight runner.
///
/// Default: smoke model (fast sanity). Set GATE_MODEL to a catalog id (e.g. gemma4-e2b-4bit,
/// qwen3-4b-4bit) for a real gate. The corpus is NEVER edited to make a model pass.
final class ModelQualityGateTests: XCTestCase {

    private struct GateQuery: Decodable {
        let id: String
        let question: String
        let expectRefusal: Bool
    }

    @MainActor
    func testModelQualityGate() async throws {
        let modelID = ProcessInfo.processInfo.environment["GATE_MODEL"]
        let entry = modelID.flatMap { id in ModelCatalog.llms.first { $0.id == id } } ?? ModelCatalog.smokeTestLLM

        // Load frozen corpus.
        let bundle = Bundle(for: ModelQualityGateTests.self)
        guard let dir = bundle.url(forResource: "EvalCorpus", withExtension: nil) else {
            throw XCTSkip("EvalCorpus not bundled")
        }
        let docText = try String(contentsOf: dir.appendingPathComponent("doc-01-hanh-chinh.txt"), encoding: .utf8)
        let qData = try Data(contentsOf: dir.appendingPathComponent("queries.json"))
        struct File: Decodable { let queries: [GateQuery] }
        let queries = try JSONDecoder().decode(File.self, from: qData).queries

        // Ingest the doc into a real store via the real ingest path (chunks + spans).
        let store = try NotebookStore(inMemory: true)
        let ctx = store.context
        let nb = Notebook(title: "Corpus"); ctx.insert(nb)
        let doc = try PlainTextExtractor().extract(docText, title: "doc-01-hanh-chinh")
        try SourceIngestor(context: ctx, hasModelTokenizer: false).ingest(doc, kind: .text, into: nb)
        try ctx.save()

        // Real engine + embedder.
        let engine = try await MLXTextEngine(entry: entry, contextWindow: 4096)
        let embedder = try await MLXEmbeddingProvider.loadDefaultVietnamese()

        // Build the pipeline once; reuse per query (each turn is stateless).
        let index = buildIndex(nb)
        let resolver = SwiftDataTargetResolver(context: ctx, notebookID: nb.id)
        let service = RetrievalService(
            llm: EngineRetrievalLLM(engine: engine),
            embedder: MLXQueryEmbedder(provider: embedder),
            index: index, resolver: resolver)
        let pipeline = ChatPipeline(retrieval: service, engine: engine, language: .vi)

        var refusedCorrect = 0, refusalTotal = 0
        var groundedCorrect = 0, answerableTotal = 0

        print("=== MODEL QUALITY GATE — model: \(entry.id) ===")
        for q in queries {
            let r = try await pipeline.run(question: q.question, hasSources: true)
            let refused = r.citations.isEmpty && isRefusalPhrasing(r.answer)
            if q.expectRefusal {
                refusalTotal += 1
                if refused { refusedCorrect += 1 }
                print("| \(q.id) | refusal | \(refused ? "OK" : "MISS") |")
            } else {
                answerableTotal += 1
                // Grounded = produced ≥1 valid citation and did not refuse.
                let grounded = !refused && !r.citations.isEmpty && r.invalidMarkers.isEmpty
                if grounded { groundedCorrect += 1 }
                print("| \(q.id) | answerable | \(grounded ? "GROUNDED" : "WEAK") cites=\(r.citations.count) invalid=\(r.invalidMarkers.count) |")
            }
        }

        let refusalRate = refusalTotal > 0 ? Double(refusedCorrect) / Double(refusalTotal) : 1
        let groundRate = answerableTotal > 0 ? Double(groundedCorrect) / Double(answerableTotal) : 0
        print("=== SUMMARY \(entry.id): refusal \(refusedCorrect)/\(refusalTotal) (\(pct(refusalRate))) | grounded \(groundedCorrect)/\(answerableTotal) (\(pct(groundRate))) ===")

        // The gate ASSERTS the run happened and produced measurements — quality thresholds are
        // recorded, not hard-failed here (the overnight report is the deliverable; a weak model is
        // a demotion decision, not a red test). Smoke model is too small to grade on quality.
        XCTAssertGreaterThan(queries.count, 0)
        XCTAssertEqual(refusalTotal + answerableTotal, queries.count)
    }

    private func pct(_ x: Double) -> String { String(format: "%.0f%%", x * 100) }

    /// Refusal detection heuristic (KNOWN BIAS — documented for the overnight report reader): keys
    /// on "không" + a refusal fragment. Only consulted when `citations.isEmpty` at the call site,
    /// so a grounded answer that merely says "không có X nhưng có Y" WITH a citation is never
    /// misclassified. A cite-less hedge could still read as refusal — corroborate against the
    /// SUMMARY when interpreting borderline models. Real models paraphrase, so this stays loose.
    private func isRefusalPhrasing(_ answer: String) -> Bool {
        let a = answer.lowercased()
        return a.contains("không") && (a.contains("đề cập") || a.contains("không có") ||
                                       a.contains("không tìm") || a.contains("không nằm") ||
                                       a.contains("sổ tay"))
    }

    @MainActor
    private func buildIndex(_ notebook: Notebook) -> HybridMemoryIndex {
        var index = HybridMemoryIndex()
        for source in notebook.sources {
            let entries = source.chunks.map {
                IndexEntry(chunkID: $0.id.uuidString, text: $0.enrichedText,
                           embedding: $0.embedding, embedderID: $0.embedderID)
            }
            if !entries.isEmpty { index.add(entries, sourceID: source.id.uuidString) }
        }
        return index
    }
}
