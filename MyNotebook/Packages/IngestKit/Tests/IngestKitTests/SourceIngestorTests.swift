import Foundation
import Testing
import SwiftData
@testable import IngestKit
import NotebookCore

@MainActor
struct SourceIngestorTests {

    private func store() throws -> NotebookStore { try NotebookStore(inMemory: true) }

    @Test func ingestPersistsSourceAndChunksWithValidOffsets() throws {
        let s = try store()
        let ctx = s.context
        let nb = Notebook(title: "N"); ctx.insert(nb)

        let text = String(repeating: "Câu văn tiếng Việt có dấu. ", count: 60)
        let doc = ExtractedDocument(fullText: text, metadata: DocumentMetadata(title: "Tài liệu"))
        let ingestor = SourceIngestor(context: ctx, chunker: TextChunker(targetTokens: 30), hasModelTokenizer: false)

        let source = try ingestor.ingest(doc, kind: .text, into: nb)
        #expect(source.title == "Tài liệu")
        #expect(source.ingestState == .approxChunked)  // no model tokenizer
        #expect(!source.chunks.isEmpty)

        // Offsets round-trip into fullText exactly (citation anchor correctness).
        let utf16 = Array(source.fullText.utf16)
        for c in source.chunks {
            #expect(c.charStart >= 0 && c.charEnd <= utf16.count && c.charStart < c.charEnd)
            let sub = String(decoding: utf16[c.charStart..<c.charEnd], as: UTF16.self)
            #expect(sub == c.text)
        }
    }

    @Test func chunkedStateWhenTokenizerAvailable() throws {
        let s = try store()
        let ctx = s.context
        let nb = Notebook(title: "N"); ctx.insert(nb)
        let doc = ExtractedDocument(fullText: "Ngắn gọn.")
        let source = try SourceIngestor(context: ctx, hasModelTokenizer: true)
            .ingest(doc, kind: .text, into: nb)
        #expect(source.ingestState == .chunked)
    }

    @Test func resumableSourcesExcludesTerminalStates() throws {
        let s = try store()
        let ctx = s.context
        let nb = Notebook(title: "N"); ctx.insert(nb)

        let a = Source(kind: .text, title: "A", fullText: "x", ingestState: .indexed); a.notebook = nb; ctx.insert(a)
        let b = Source(kind: .text, title: "B", fullText: "y", ingestState: .chunked); b.notebook = nb; ctx.insert(b)
        let c = Source(kind: .text, title: "C", fullText: "z", ingestState: .failed); c.notebook = nb; ctx.insert(c)
        try ctx.save()

        let resumable = SourceIngestor.resumableSources(in: nb).map(\.title).sorted()
        #expect(resumable == ["B"])  // indexed + failed are terminal
    }
}
