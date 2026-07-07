import Foundation
import SwiftData
import NotebookCore

/// Copy sources (with their chunks, embeddings, and section summaries) into another notebook —
/// NO re-extraction/re-embedding. Runs in its OWN background ModelContext (worker pattern —
/// duplicating hundreds of [Float] embedding rows on the main context would jank the UI, the
/// exact reason EnrichmentWorker exists).
///
/// Copyable set: {indexed, failed, approxChunked} (approxChunked is terminal-until-a-model-
/// installs — the normal state on model-less installs; its copy legitimately enriches later).
/// Actively-enriching sources {extracted, chunked, prefixed, embedded} refuse — never duplicate
/// half-enriched state.
actor SourceCopyService {
    private let container: ModelContainer
    init(container: ModelContainer) { self.container = container }

    static let copyableStates: Set<IngestState> = [.indexed, .failed, .approxChunked]

    enum CopyError: Error { case sourceBusy(title: String), notFound }

    /// Copy `sourceIDs` from wherever they live into `targetNotebookID`. Returns copied count.
    func copy(sourceIDs: [UUID], toNotebook targetNotebookID: UUID) throws -> Int {
        let ctx = ModelContext(container)
        guard let target = try ctx.fetch(FetchDescriptor<Notebook>(
            predicate: #Predicate { $0.id == targetNotebookID })).first else { throw CopyError.notFound }

        var copied = 0
        for sid in sourceIDs {
            guard let src = try ctx.fetch(FetchDescriptor<Source>(
                predicate: #Predicate { $0.id == sid })).first else { continue }
            guard Self.copyableStates.contains(src.ingestState) else {
                throw CopyError.sourceBusy(title: src.title)
            }

            let newSource = Source(kind: src.kind, title: src.title, fullText: src.fullText,
                                   ingestState: src.ingestState)
            newSource.originalURL = src.originalURL
            newSource.author = src.author
            newSource.publisher = src.publisher
            newSource.publishedDate = src.publishedDate
            newSource.notebook = target
            ctx.insert(newSource)

            // Chunks: ALL stored fields, embeddings included — the whole point is no re-embed.
            for c in src.chunks {
                let nc = Chunk(text: c.text, charStart: c.charStart, charEnd: c.charEnd,
                               orderIndex: c.orderIndex)
                nc.contextPrefix = c.contextPrefix
                nc.sectionTitle = c.sectionTitle
                nc.embedding = c.embedding
                nc.embedderID = c.embedderID
                nc.embedderDims = c.embedderDims
                nc.embeddedWithPrefix = c.embeddedWithPrefix
                nc.source = newSource
                ctx.insert(nc)
            }

            // Section summaries: BOTH parents (red team — overview retrieval filters on
            // summary.notebook; missing it makes copied sources vanish from overview answers).
            for s in src.sectionSummaries {
                let ns = SectionSummary(title: s.title, summary: s.summary,
                                        startChunk: s.startChunk, endChunk: s.endChunk)
                ns.source = newSource
                ns.notebook = target
                ctx.insert(ns)
            }
            copied += 1
        }
        try ctx.save()
        return copied
    }
}
