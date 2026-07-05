import Foundation
import Testing
import SwiftData
@testable import NotebookCore

@MainActor
struct ModelGraphTests {

    private func makeStore() throws -> NotebookStore {
        try NotebookStore(inMemory: true)
    }

    @Test func fullGraphRoundTrips() throws {
        let store = try makeStore()
        let ctx = store.context

        let nb = Notebook(title: "Sổ tay Thử nghiệm")
        ctx.insert(nb)

        let src = Source(kind: .pdf, title: "Tài liệu A", fullText: "Xin chào thế giới. Đây là nội dung.")
        src.notebook = nb
        ctx.insert(src)

        let chunk = Chunk(text: "Xin chào thế giới.", charStart: 0, charEnd: 18, orderIndex: 0)
        chunk.source = src
        chunk.embedding = [0.1, 0.2, 0.3]
        chunk.embedderID = "multilingual-e5-small"
        chunk.embedderDims = 3
        ctx.insert(chunk)

        let session = ChatSession(title: "Phiên 1")
        session.notebook = nb
        ctx.insert(session)

        let msg = ChatMessage(role: .assistant, text: "Câu trả lời [1].")
        msg.session = session
        ctx.insert(msg)

        // Citation targets a chunk by its stable app UUID (not persistentModelID).
        let cite = Citation(markerIndex: 1, targetKind: .chunk, targetID: chunk.id.uuidString)
        cite.message = msg
        ctx.insert(cite)

        try ctx.save()

        let notebooks = try ctx.fetch(FetchDescriptor<Notebook>())
        #expect(notebooks.count == 1)
        let fetched = notebooks[0]
        #expect(fetched.sources.count == 1)
        #expect(fetched.sources[0].chunks.count == 1)
        #expect(fetched.sources[0].chunks[0].embedderDims == 3)
        #expect(fetched.sessions[0].messages[0].citations[0].markerIndex == 1)

        // Citation resolves to its target chunk by stored UUID (click-to-source path).
        let targetUUID = UUID(uuidString: fetched.sessions[0].messages[0].citations[0].targetID)!
        let resolved = try ctx.fetch(FetchDescriptor<Chunk>(
            predicate: #Predicate { $0.id == targetUUID }))
        #expect(resolved.count == 1)
    }

    @Test func deletedTargetIsDetectableAsDangling() throws {
        let store = try makeStore()
        let ctx = store.context

        let nb = Notebook(title: "N"); ctx.insert(nb)
        let src = Source(kind: .text, title: "S", fullText: "abc"); src.notebook = nb; ctx.insert(src)
        let chunk = Chunk(text: "abc", charStart: 0, charEnd: 3, orderIndex: 0)
        chunk.source = src; ctx.insert(chunk)
        let chunkID = chunk.id
        try ctx.save()

        // Delete the source (cascades the chunk), then resolution must return nil ⇒ dangling.
        ctx.delete(src)
        try ctx.save()

        let resolved = try ctx.fetch(FetchDescriptor<Chunk>(
            predicate: #Predicate { $0.id == chunkID }))
        #expect(resolved.isEmpty)  // deterministic dangling detection → render disabled marker
    }

    @Test func deletingSourceCascadesSectionSummaries() throws {
        let store = try makeStore()
        let ctx = store.context

        let nb = Notebook(title: "N"); ctx.insert(nb)
        let src = Source(kind: .pdf, title: "S", fullText: "abc def"); src.notebook = nb; ctx.insert(src)
        let sec = SectionSummary(title: "Phần 1", summary: "Tóm tắt", startChunk: 0, endChunk: 1)
        sec.source = src
        sec.notebook = nb
        ctx.insert(sec)
        try ctx.save()

        #expect(try ctx.fetchCount(FetchDescriptor<SectionSummary>()) == 1)
        ctx.delete(src)
        try ctx.save()
        #expect(try ctx.fetchCount(FetchDescriptor<SectionSummary>()) == 0)  // no orphan summaries
    }

    @Test func cascadeDeleteRemovesChildren() throws {
        let store = try makeStore()
        let ctx = store.context

        let nb = Notebook(title: "N")
        ctx.insert(nb)
        let src = Source(kind: .text, title: "S", fullText: "abc")
        src.notebook = nb
        ctx.insert(src)
        let chunk = Chunk(text: "abc", charStart: 0, charEnd: 3, orderIndex: 0)
        chunk.source = src
        ctx.insert(chunk)
        try ctx.save()

        #expect(try ctx.fetchCount(FetchDescriptor<Chunk>()) == 1)

        ctx.delete(src)
        try ctx.save()

        #expect(try ctx.fetchCount(FetchDescriptor<Source>()) == 0)
        #expect(try ctx.fetchCount(FetchDescriptor<Chunk>()) == 0)
    }

    @Test func polymorphicCitationTargets() throws {
        let store = try makeStore()
        let ctx = store.context

        let nb = Notebook(title: "N")
        ctx.insert(nb)
        let session = ChatSession(title: "S")
        session.notebook = nb
        ctx.insert(session)
        let msg = ChatMessage(role: .assistant, text: "Tổng quan [1][2].")
        msg.session = session
        ctx.insert(msg)

        let chunkCite = Citation(markerIndex: 1, targetKind: .chunk, targetID: UUID().uuidString)
        chunkCite.message = msg
        let sectionCite = Citation(markerIndex: 2, targetKind: .section, targetID: UUID().uuidString)
        sectionCite.message = msg
        ctx.insert(chunkCite)
        ctx.insert(sectionCite)
        try ctx.save()

        let cites = try ctx.fetch(FetchDescriptor<Citation>()).sorted { $0.markerIndex < $1.markerIndex }
        #expect(cites.count == 2)
        #expect(cites[0].targetKind == .chunk)
        #expect(cites[1].targetKind == .section)
    }

    @Test func ingestStateDefaultsAndTransitions() throws {
        let src = Source(kind: .pdf, title: "S", fullText: "x")
        #expect(src.ingestState == .extracted)
        src.ingestState = .indexed
        #expect(src.ingestStateRaw == "indexed")
    }

    @Test func chunkEnrichedTextPrependsPrefix() {
        let c = Chunk(text: "nội dung", charStart: 0, charEnd: 8, orderIndex: 0,
                      contextPrefix: "Phần 1 của tài liệu.")
        #expect(c.enrichedText == "Phần 1 của tài liệu.\n\nnội dung")

        let bare = Chunk(text: "nội dung", charStart: 0, charEnd: 8, orderIndex: 0)
        #expect(bare.enrichedText == "nội dung")
    }
}
