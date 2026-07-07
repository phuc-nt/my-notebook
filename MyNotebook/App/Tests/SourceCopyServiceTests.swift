import XCTest
import SwiftData
import RetrievalKit
import NotebookCore
@testable import MyNotebook_macOS

/// Copy-to-notebook must carry EVERYTHING retrieval needs (chunks incl. embeddings +
/// SectionSummary with BOTH parents) so the target answers immediately with no re-enrichment,
/// and must refuse actively-enriching sources.
@MainActor
final class SourceCopyServiceTests: XCTestCase {

    private func seed() throws -> (NotebookStore, UUID, UUID, UUID) {
        let store = try NotebookStore(inMemory: true)
        let ctx = store.context
        let a = Notebook(title: "A"); ctx.insert(a)
        let b = Notebook(title: "B"); ctx.insert(b)
        let src = Source(kind: .text, title: "Quy định", fullText: "Thời hạn xử lý là mười lăm ngày.",
                         ingestState: .indexed)
        src.notebook = a; ctx.insert(src)
        let c = Chunk(text: "Thời hạn xử lý là mười lăm ngày.", charStart: 0, charEnd: 32, orderIndex: 0)
        c.contextPrefix = "Về thời hạn."
        c.embedding = [0.1, 0.2, 0.3]; c.embedderID = "e5"; c.embedderDims = 3; c.embeddedWithPrefix = true
        c.source = src; ctx.insert(c)
        let ss = SectionSummary(title: "Mục 1", summary: "Thời hạn xử lý hồ sơ", startChunk: 0, endChunk: 0)
        ss.source = src; ss.notebook = a; ctx.insert(ss)
        try ctx.save()
        return (store, a.id, b.id, src.id)
    }

    func testCopyCarriesEmbeddingsAndSummariesWithBothParents() async throws {
        let (store, _, bID, srcID) = try seed()
        let svc = SourceCopyService(container: store.container)
        let n = try await svc.copy(sourceIDs: [srcID], toNotebook: bID)
        XCTAssertEqual(n, 1)

        do {
            let ctx = store.context
            let copied = try ctx.fetch(FetchDescriptor<Source>()).filter { $0.notebook?.id == bID }
            XCTAssertEqual(copied.count, 1)
            let chunk = copied[0].chunks[0]
            XCTAssertEqual(chunk.embedding, [0.1, 0.2, 0.3])
            XCTAssertEqual(chunk.embedderID, "e5")
            XCTAssertEqual(chunk.embedderDims, 3)
            XCTAssertTrue(chunk.embeddedWithPrefix)
            XCTAssertEqual(chunk.contextPrefix, "Về thời hạn.")
            XCTAssertEqual(copied[0].ingestState, .indexed)
            // Summary: BOTH parents (overview retrieval filters on notebook).
            let sums = try ctx.fetch(FetchDescriptor<SectionSummary>()).filter { $0.notebook?.id == bID }
            XCTAssertEqual(sums.count, 1, "summary missing notebook parent — invisible to overview retrieval")
            XCTAssertEqual(sums[0].source?.id, copied[0].id)
        }
    }

    func testRefusesActivelyEnrichingSource() async throws {
        let (store, aID, bID, _) = try seed()
        let ctx = store.context
        let a = try ctx.fetch(FetchDescriptor<Notebook>(predicate: #Predicate { $0.id == aID })).first!
        let busy = Source(kind: .text, title: "Đang xử lý", fullText: "x", ingestState: .chunked)
        busy.notebook = a; ctx.insert(busy); try ctx.save()
        let busyID = busy.id
        let svc = SourceCopyService(container: store.container)
        do {
            _ = try await svc.copy(sourceIDs: [busyID], toNotebook: bID)
            XCTFail("copied a mid-enrichment source")
        } catch { /* expected */ }
    }
}
