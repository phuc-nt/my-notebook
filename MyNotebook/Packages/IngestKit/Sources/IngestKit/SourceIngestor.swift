import Foundation
import SwiftData
import NotebookCore

/// Orchestrates one source's ingestion, driving the persisted `Source.ingestState` machine so a
/// crash/kill mid-run is resumable (red-team fix). This layer owns: extraction → chunking →
/// persistence of `Source` + `Chunk` rows with valid offsets. Enrichment stages (contextual
/// prefix, section summaries, embeddings) run afterward as a background continuation driven by
/// the same state machine — those need the LLM/embedder and are wired in Phase 5/6; here we take
/// the source to `chunked` (or `approxChunked` when no tokenizer is available).
///
/// `@MainActor` because it mutates the SwiftData main context; extraction itself is synchronous
/// and CPU-bound (callers should invoke off the main thread for large files, then hop back to
/// persist, or use a background ModelContext — left to the app layer).
@MainActor
public struct SourceIngestor {
    private let context: ModelContext
    private let chunker: TextChunker
    /// Whether a real model tokenizer is available (chunks → `.chunked`); else char-approx
    /// sizing and `.approxChunked` (enriched later without re-chunking).
    private let hasModelTokenizer: Bool

    public init(context: ModelContext, chunker: TextChunker = TextChunker(), hasModelTokenizer: Bool = false) {
        self.context = context
        self.chunker = chunker
        self.hasModelTokenizer = hasModelTokenizer
    }

    /// Ingest an already-extracted document into a persisted Source + Chunks under `notebook`.
    /// Returns the created Source. Offsets are set once here and never recomputed.
    @discardableResult
    public func ingest(_ extracted: ExtractedDocument, kind: SourceKind, into notebook: Notebook) throws -> Source {
        let source = Source(
            kind: kind,
            title: extracted.metadata.title ?? "Nguồn không tên",
            fullText: extracted.fullText,
            originalURL: extracted.metadata.sourceURL,
            ingestState: .extracted
        )
        source.author = extracted.metadata.author
        source.publisher = extracted.metadata.publisher
        source.publishedDate = extracted.metadata.publishedDate
        source.notebook = notebook
        context.insert(source)

        // Chunk. Offsets are UTF-16 indices into fullText (citation anchor substrate).
        let spans = chunker.chunk(extracted.fullText)
        for span in spans {
            let chunk = Chunk(
                text: span.text,
                charStart: span.charStart,
                charEnd: span.charEnd,
                orderIndex: span.orderIndex,
                sectionTitle: span.sectionTitle
            )
            chunk.source = source
            context.insert(chunk)
        }

        source.ingestState = hasModelTokenizer ? .chunked : .approxChunked
        try context.save()
        return source
    }

    /// Sources needing resume/repair on notebook open: anything not in a terminal state.
    public static func resumableSources(in notebook: Notebook) -> [Source] {
        notebook.sources.filter { $0.ingestState != .indexed && $0.ingestState != .failed }
    }
}
