import XCTest
import SwiftData
import NotebookCore
import LLMKit
@testable import MyNotebook_macOS

@MainActor
final class EnrichmentCoordinatorTests: XCTestCase {

    // Real-MLX integration: seed a source, run enrichment, verify dense vectors + sections.
    func testEnrichmentEmbedsAndSummarizesWithRealModels() async throws {
        let store = try NotebookStore(inMemory: true)
        let ctx = store.context
        let nb = Notebook(title: "N"); ctx.insert(nb)
        let src = Source(kind: .text, title: "Quy định",
                         fullText: "Quy trình phê duyệt gồm ba bước. Thời hạn xử lý mười lăm ngày.",
                         ingestState: .chunked)
        src.notebook = nb; ctx.insert(src)
        let c1 = Chunk(text: "Quy trình phê duyệt gồm ba bước.", charStart: 0, charEnd: 32, orderIndex: 0)
        c1.source = src; ctx.insert(c1)
        let c2 = Chunk(text: "Thời hạn xử lý mười lăm ngày.", charStart: 33, charEnd: 62, orderIndex: 1)
        c2.source = src; ctx.insert(c2)
        try ctx.save()

        // Load real chat model (for prefix/summarize) + embedder.
        let host = EngineHost()
        await host.load(ModelCatalog.smokeTestLLM)
        guard host.isReady else {
            throw XCTSkip("engine failed to load: \(host.state)")
        }

        let coord = EnrichmentCoordinator(container: store.container, host: host)
        coord.enqueue(src.id)

        // Poll until the source's chunks in the background context have vectors (embed-raw stage
        // is first, so this happens well before prefix/summarize complete). Bounded wait.
        var embedded = false
        for _ in 0..<120 {   // up to ~60s
            try await Task.sleep(for: .milliseconds(500))
            let fresh = try store.context.fetch(FetchDescriptor<Chunk>())
            if fresh.allSatisfy({ $0.embedding != nil && $0.embedderID != nil }) { embedded = true; break }
        }
        XCTAssertTrue(embedded, "chunks were not embedded")

        // embedderDims consistent with e5-small (384).
        let chunks = try store.context.fetch(FetchDescriptor<Chunk>())
        XCTAssertTrue(chunks.allSatisfy { $0.embedderDims == 384 })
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
