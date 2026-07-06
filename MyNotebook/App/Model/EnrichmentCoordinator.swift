import Foundation
import Observation
import SwiftData
import NotebookCore
import IngestKit
import LLMKit

/// Adapts a TextEngine to IngestKit's EnrichmentLLM (prefix/summarize calls).
struct EngineEnrichmentLLM: EnrichmentLLM {
    let engine: any TextEngine
    func complete(system: String, user: String) async throws -> String {
        try await engine.complete(Prompt(system: system, user: user))
    }
}

/// Drives per-source background enrichment (red-team canonical order):
/// `chunked → embedded (raw vectors) → prefixed (prefix + re-embed enrichedText) → indexed
/// (section summaries)`. Dense retrieval is available right after the embed-raw stage, so the
/// slow prefixer never gates it.
///
/// Safety invariants (from red-team review):
///  - SINGLE-FLIGHT: an `activeOrQueued` set, checked+inserted synchronously, one consumer task.
///  - SNAPSHOT: engine/embedder/embedderID captured ONCE per source (model-swap safe).
///  - YIELD: awaits `EngineHost.interactiveTurns == 0` between chunks.
///  - CANCEL: `cancel(sourceID:)`/`cancelAll()` awaited by delete + model-swap paths.
///  - VALIDATE: re-checks the source still exists before each stage write (delete race).
///  - Uses a BACKGROUND ModelContext (not mainContext) for the many [Float] writes.
@MainActor
@Observable
public final class EnrichmentCoordinator {
    private let container: ModelContainer
    private unowned let host: EngineHost

    private var activeOrQueued: Set<UUID> = []
    private var queue: [UUID] = []
    private var consumer: Task<Void, Never>?
    private var cancelledSources: Set<UUID> = []

    public init(container: ModelContainer, host: EngineHost) {
        self.container = container
        self.host = host
    }

    /// Enqueue a source for enrichment (idempotent — double triggers are no-ops).
    public func enqueue(_ sourceID: UUID) {
        guard host.engine != nil, host.embedder != nil else { return }
        if activeOrQueued.contains(sourceID) { return }   // single-flight
        activeOrQueued.insert(sourceID)
        queue.append(sourceID)
        startConsumerIfNeeded()
    }

    /// Enqueue all non-terminal / prefix-stale sources of a notebook (called on open + model-ready).
    public func enqueueResumable(_ notebook: Notebook) {
        for source in notebook.sources where needsEnrichment(source) {
            enqueue(source.id)
        }
    }

    private func needsEnrichment(_ source: Source) -> Bool {
        // Not yet indexed, OR indexed but some chunk is prefix-stale / wrong-embedder.
        if source.ingestState != .indexed && source.ingestState != .failed
            && source.ingestState != .extracted { return true }
        let currentEmbedder = host.embedder?.embedderID
        return source.chunks.contains { chunkNeedsEmbed($0, currentEmbedder: currentEmbedder) }
    }

    /// Cancel enrichment for one source and await the consumer noticing it.
    public func cancel(sourceID: UUID) async {
        cancelledSources.insert(sourceID)
        activeOrQueued.remove(sourceID)
        queue.removeAll { $0 == sourceID }
        // Let the consumer observe the flag at its next chunk boundary.
        await Task.yield()
    }

    /// Cancel everything (model swap/delete). Awaits the consumer stopping.
    public func cancelAll() async {
        cancelledSources.formUnion(activeOrQueued)
        queue.removeAll()
        consumer?.cancel()
        _ = await consumer?.value
        consumer = nil
        activeOrQueued.removeAll()
        cancelledSources.removeAll()
    }

    // MARK: - Consumer

    private func startConsumerIfNeeded() {
        guard consumer == nil else { return }
        consumer = Task { [weak self] in
            await self?.drain()
            self?.consumer = nil
        }
    }

    private func drain() async {
        while let next = dequeue() {
            await enrich(sourceID: next)
            activeOrQueued.remove(next)
        }
    }

    private func dequeue() -> UUID? { queue.isEmpty ? nil : queue.removeFirst() }

    // MARK: - Per-source enrichment (background context)

    private func enrich(sourceID: UUID) async {
        // Snapshot engine/embedder ONCE (model-swap safety). Coordinator is @MainActor so we can
        // read host directly.
        guard let eng = host.engine, let emb = host.embedder else { return }
        let embedderID = emb.embedderID
        let ctx = ModelContext(container)
        let llm = EngineEnrichmentLLM(engine: eng)
        let prefixer = ContextualPrefixer(llm: llm)
        let summarizer = SectionSummarizer(llm: llm)

        func fetchSource() -> Source? {
            try? ctx.fetch(FetchDescriptor<Source>(predicate: #Predicate { $0.id == sourceID })).first
        }
        func isCancelled() -> Bool { cancelledSources.contains(sourceID) || Task.isCancelled }
        func chunks(of s: Source) -> [Chunk] { s.chunks.sorted { $0.orderIndex < $1.orderIndex } }

        guard let source0 = fetchSource() else { return }  // deleted before we started
        let docTitle = source0.title

        // STAGE A — embed RAW text (dense retrieval available after this).
        for chunk in chunks(of: source0) {
            if isCancelled() { return }
            await yieldToChat()
            guard fetchSource() != nil else { return }  // delete race
            if chunkNeedsEmbed(chunk, currentEmbedder: embedderID), chunk.contextPrefix == nil {
                if let vec = try? await emb.embed([chunk.text]).first {
                    chunk.embedding = vec; chunk.embedderID = embedderID
                    chunk.embedderDims = vec.count; chunk.embeddedWithPrefix = false
                    try? ctx.save()
                }
            }
        }
        if let s = fetchSource(), s.ingestState == .chunked { s.ingestState = .embedded; try? ctx.save() }

        // STAGE B — contextual prefix + re-embed enriched text.
        for chunk in chunks(of: fetchSource() ?? source0) {
            if isCancelled() { return }
            await yieldToChat()
            guard fetchSource() != nil else { return }
            if chunk.contextPrefix == nil {
                if let pfx = try? await prefixer.prefix(chunkText: chunk.text, documentTitle: docTitle,
                                                        sectionTitle: chunk.sectionTitle), !pfx.isEmpty {
                    chunk.contextPrefix = pfx
                    if let vec = try? await emb.embed([chunk.enrichedText]).first {
                        chunk.embedding = vec; chunk.embedderID = embedderID
                        chunk.embedderDims = vec.count; chunk.embeddedWithPrefix = true
                    }
                    try? ctx.save()
                }
            } else if chunkNeedsEmbed(chunk, currentEmbedder: embedderID) {
                // Prefix exists but embedding is stale (prefix-stale or wrong embedder) → re-embed.
                if let vec = try? await emb.embed([chunk.enrichedText]).first {
                    chunk.embedding = vec; chunk.embedderID = embedderID
                    chunk.embedderDims = vec.count; chunk.embeddedWithPrefix = true
                    try? ctx.save()
                }
            }
        }
        if let s = fetchSource(), s.ingestState == .embedded { s.ingestState = .prefixed; try? ctx.save() }

        // STAGE C — section summaries (once).
        if let s = fetchSource(), s.sectionSummaries.isEmpty {
            if isCancelled() { return }
            let texts = chunks(of: s).map(\.text)
            let groups = (try? await summarizer.summarize(chunkTexts: texts)) ?? nil
            if let groups {
                guard let s2 = fetchSource() else { return }
                for g in groups {
                    let summary = SectionSummary(title: g.title, summary: g.summary,
                                                 startChunk: g.startChunk, endChunk: g.endChunk)
                    summary.source = s2
                    summary.notebook = s2.notebook
                    ctx.insert(summary)
                }
                try? ctx.save()
            }
        }
        if let s = fetchSource(), s.ingestState == .prefixed { s.ingestState = .indexed; try? ctx.save() }
    }

    /// A chunk needs (re)embedding if it has no vector, a different embedder, or a prefix its
    /// vector doesn't reflect (prefix-stale).
    private func chunkNeedsEmbed(_ chunk: Chunk, currentEmbedder: String?) -> Bool {
        if chunk.embedding == nil { return true }
        if let cur = currentEmbedder, chunk.embedderID != cur { return true }
        if chunk.contextPrefix != nil && !chunk.embeddedWithPrefix { return true }
        return false
    }

    /// Pause between chunks while an interactive chat turn is running.
    private func yieldToChat() async {
        while host.interactiveTurns > 0 {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
        }
    }
}
