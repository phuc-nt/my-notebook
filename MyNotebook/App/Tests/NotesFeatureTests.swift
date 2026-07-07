import XCTest
import SwiftData
import NotebookCore
import IngestKit
@testable import MyNotebook_macOS

/// Notes (NotebookLM loop): save an answer with citation-title snapshot; convert a note into a
/// retrievable source via the normal ingest path; re-convert guarded until the source is deleted.
@MainActor
final class NotesFeatureTests: XCTestCase {

    private func seed() throws -> (NotebookStore, Notebook, ChatSession, ChatViewModel) {
        let store = try NotebookStore(inMemory: true)
        let ctx = store.context
        let nb = Notebook(title: "NB"); ctx.insert(nb)
        let src = Source(kind: .text, title: "Quy định ABC", fullText: "Thời hạn là 15 ngày.",
                         ingestState: .indexed)
        src.notebook = nb; ctx.insert(src)
        let chunk = Chunk(text: "Thời hạn là 15 ngày.", charStart: 0, charEnd: 20, orderIndex: 0)
        chunk.source = src; ctx.insert(chunk)
        let session = ChatSession(title: "S"); session.notebook = nb; ctx.insert(session)
        try ctx.save()
        let vm = ChatViewModel(context: ctx, notebook: nb, session: session,
                               engine: nil, embedder: nil, host: nil)
        return (store, nb, session, vm)
    }

    func testSaveAnswerToNoteWithCitationSnapshot() throws {
        let (store, nb, session, vm) = try seed()
        let ctx = store.context
        // A user question followed by an assistant answer citing the chunk.
        let q = ChatMessage(role: .user, text: "Thời hạn xử lý hồ sơ là bao lâu theo quy định?")
        q.session = session; ctx.insert(q)
        let a = ChatMessage(role: .assistant, text: "Thời hạn là 15 ngày. [1]")
        a.session = session; ctx.insert(a)
        let chunkID = nb.sources[0].chunks[0].id.uuidString
        let cite = Citation(markerIndex: 1, targetKind: .chunk, targetID: chunkID)
        cite.message = a; ctx.insert(cite)
        try ctx.save()

        let note = vm.saveToNote(a)

        XCTAssertEqual(note.title, "Thời hạn xử lý hồ sơ")  // first 6 tokens of the question
        XCTAssertEqual(note.markdown, "Thời hạn là 15 ngày. [1]")
        XCTAssertEqual(note.citationsSnapshot, "Nguồn: Quy định ABC")
        XCTAssertEqual(note.originSessionID, session.id)
        XCTAssertEqual(nb.notes.count, 1)
    }

    func testConvertNoteToSourceViaNormalIngest() throws {
        let (store, nb, _, _) = try seed()
        let ctx = store.context
        let note = Note(title: "Ghi chú chuyển", markdown: "Nội dung ghi chú cần tra cứu sau này.")
        note.notebook = nb; ctx.insert(note); try ctx.save()

        // Same path NoteEditorSheet.convertToSource uses.
        let doc = try PlainTextExtractor().extract(note.markdown, title: note.title)
        try SourceIngestor(context: ctx, hasModelTokenizer: false).ingest(doc, kind: .text, into: nb)
        let created = nb.sources.sorted(by: { $0.addedAt > $1.addedAt }).first { $0.title == note.title }
        XCTAssertNotNil(created, "converted source not created")
        note.convertedSourceID = created!.id
        try ctx.save()

        // Chunked + retrievable-shape (approxChunked without a model — BM25-able).
        XCTAssertFalse(created!.chunks.isEmpty)
        XCTAssertEqual(created!.ingestState, .approxChunked)

        // Deleting the source re-enables conversion (the editor's guard reads this).
        let sid = created!.id
        ctx.delete(created!); try ctx.save()
        let stillThere = (try? ctx.fetchCount(FetchDescriptor<Source>(
            predicate: #Predicate { $0.id == sid }))) ?? 0
        XCTAssertEqual(stillThere, 0)
    }
}
