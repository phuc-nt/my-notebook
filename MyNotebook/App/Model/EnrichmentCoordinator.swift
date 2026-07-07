import Foundation
import Observation
import SwiftData
import NotebookCore
import IngestKit
import LLMKit

/// Adapts a TextEngine to IngestKit's EnrichmentLLM (prefix/summarize calls).
/// Enrichment is a MECHANICAL job — reasoning is pure waste here (a Qwen3-class model "thinks"
/// 200-500 tokens before every 1-2 sentence prefix → hours per document). We ask the model not
/// to think (Qwen3 honors the /no_think soft switch; other models ignore it) and ALWAYS strip
/// any <think> block from the output — un-stripped reasoning was being stored into
/// contextPrefix, polluting embeddings AND the chat prompt's source text.
struct EngineEnrichmentLLM: EnrichmentLLM {
    let engine: any TextEngine
    func complete(system: String, user: String) async throws -> String {
        let out = try await engine.complete(Prompt(system: system + "\n/no_think", user: user))
        return ReasoningSplitter.answerBody(out)
    }
}

/// Drives per-source background enrichment (red-team canonical order):
/// `chunked/approxChunked → embedded (raw vectors) → prefixed (prefix + re-embed) → indexed
/// (section summaries)`. Dense retrieval is available right after the embed-raw stage.
///
/// The @MainActor coordinator owns the queue + single-flight set + cancel flags and reads the
/// host. The actual embed/prefix/summarize work + SQLite writes run OFF the main actor in
/// `EnrichmentWorker` (its own `ModelContext`), so hundreds of [Float] writes don't jank the UI.
@MainActor
@Observable
public final class EnrichmentCoordinator {
    private let container: ModelContainer
    private unowned let host: EngineHost

    private var activeOrQueued: Set<UUID> = []
    private var queue: [UUID] = []
    private var consumer: Task<Void, Never>?
    /// Fast-lane embed tasks (fire immediately, outside the serial consumer) — tracked so a model
    /// swap can cancel + await them before releasing the embedder they hold.
    private var embedTasks: [Task<Void, Never>] = []
    private let worker: EnrichmentWorker

    public init(container: ModelContainer, host: EngineHost) {
        self.container = container
        self.host = host
        self.worker = EnrichmentWorker(container: container)
    }

    public func enqueue(_ sourceID: UUID) {
        // TWO LANES (embed-first): raw embedding is cheap (embedder-only, seconds) and must NOT
        // queue behind another source's slow LLM upgrade — it fires immediately in its own task
        // (the worker actor is reentrant at await points, so this interleaves with an in-flight
        // upgrade). The LLM upgrade then goes through the serial queue.
        guard let emb = host.embedder else { return }   // embed needs only the embedder
        if activeOrQueued.contains(sourceID) { return }   // single-flight (no await between check+insert)
        activeOrQueued.insert(sourceID)
        let w = worker
        let task = Task { [weak self] in
            await w.embedRaw(sourceID: sourceID, embedder: emb, embedderID: emb.embedderID)
            guard let self else { return }
            self.embedTasks.removeAll { $0.isCancelled }
            if Task.isCancelled { self.activeOrQueued.remove(sourceID); return }
            // Source is now searchable. Queue the LLM upgrade if a chat engine exists.
            if self.host.engine != nil {
                self.queue.append(sourceID)
                self.startConsumerIfNeeded()
            } else {
                self.activeOrQueued.remove(sourceID)
            }
        }
        embedTasks.append(task)
    }

    public func enqueueResumable(_ notebook: Notebook) {
        let currentEmbedder = host.embedder?.embedderID
        for source in notebook.sources where needsEnrichment(source, currentEmbedder: currentEmbedder) {
            enqueue(source.id)
        }
    }

    private func needsEnrichment(_ source: Source, currentEmbedder: String?) -> Bool {
        if source.ingestState != .indexed && source.ingestState != .failed
            && source.ingestState != .extracted { return true }
        if source.chunks.contains(where: { chunkNeedsEmbed($0, currentEmbedder: currentEmbedder) }) { return true }
        // Data repair: earlier builds stored un-stripped <think> reasoning into prefixes/summaries.
        if source.chunks.contains(where: { $0.contextPrefix?.contains("<think") == true }) { return true }
        return source.sectionSummaries.contains { $0.summary.contains("<think") || $0.title.contains("<think") }
    }

    /// Cancel enrichment for one source; awaited by the delete path BEFORE `context.delete`.
    public func cancel(sourceID: UUID) async {
        activeOrQueued.remove(sourceID)
        queue.removeAll { $0 == sourceID }
        await worker.cancel(sourceID: sourceID)
    }

    /// Cancel everything (model swap/delete). Awaits the consumer, the fast-lane embed tasks, AND
    /// the worker stopping — so nothing still holds the old engine/embedder when EngineHost
    /// releases them for a swap (else a live task uses a freed model → crash).
    public func cancelAll() async {
        queue.removeAll()
        await worker.cancelAll()
        // Fast-lane embed tasks hold the embedder — cancel + await before the swap frees it.
        let tasks = embedTasks
        embedTasks.removeAll()
        for t in tasks { t.cancel() }
        for t in tasks { _ = await t.value }
        consumer?.cancel()
        _ = await consumer?.value
        consumer = nil
        activeOrQueued.removeAll()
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
            // Snapshot engine/embedder ONCE per source (model-swap safety) — Sendable values.
            guard let eng = host.engine, let emb = host.embedder else { activeOrQueued.remove(next); continue }
            let h = host
            let interactiveGate: @Sendable () async -> Bool = { await MainActor.run { h.interactiveTurns > 0 } }
            await worker.upgrade(sourceID: next, engine: eng, embedder: emb,
                                 embedderID: emb.embedderID, interactiveActive: interactiveGate)
            activeOrQueued.remove(next)
        }
    }

    private func dequeue() -> UUID? { queue.isEmpty ? nil : queue.removeFirst() }

}

/// A chunk needs (re)embedding if it has no vector, a different embedder, or a prefix its
/// vector doesn't reflect (prefix-stale). Pure — callable from any isolation.
func chunkNeedsEmbed(_ chunk: Chunk, currentEmbedder: String?) -> Bool {
    if chunk.embedding == nil { return true }
    if let cur = currentEmbedder, chunk.embedderID != cur { return true }
    if chunk.contextPrefix != nil && !chunk.embeddedWithPrefix { return true }
    return false
}

/// Off-main-actor worker owning its own `ModelContext`. All SQLite writes happen here, off the
/// main thread. Cancellation is cooperative via a per-source flag checked at chunk boundaries.
actor EnrichmentWorker {
    private let container: ModelContainer
    private var cancelled: Set<UUID> = []
    init(container: ModelContainer) { self.container = container }

    func cancel(sourceID: UUID) { cancelled.insert(sourceID) }
    func cancelAll() { /* flags cleared per-run; nothing resident to stop but the current await */ }

    /// FAST LANE — repair + raw embedding only (embedder, ~ms/chunk). Runs immediately on add,
    /// never queues behind an LLM upgrade, never yields to chat. Leaves the source SEARCHABLE
    /// (.embedded) in seconds.
    func embedRaw(sourceID: UUID, embedder: MLXEmbeddingProvider, embedderID: String) async {
        cancelled.remove(sourceID)
        let ctx = ModelContext(container)
        func source() -> Source? {
            try? ctx.fetch(FetchDescriptor<Source>(predicate: #Predicate { $0.id == sourceID })).first
        }
        func stop() -> Bool { cancelled.contains(sourceID) || Task.isCancelled }
        func orderedChunks() -> [Chunk] { source()?.chunks.sorted { $0.orderIndex < $1.orderIndex } ?? [] }

        // REPAIR — earlier builds stored un-stripped <think> reasoning into prefixes/summaries
        // (polluting embeddings + the chat prompt). Null them so the upgrade regenerates.
        var repaired = false
        for chunk in orderedChunks() where chunk.contextPrefix?.contains("<think") == true {
            chunk.contextPrefix = nil
            chunk.embeddedWithPrefix = false
            repaired = true
        }
        if let s = source() {
            for summary in s.sectionSummaries
            where summary.summary.contains("<think") || summary.title.contains("<think") {
                ctx.delete(summary); repaired = true
            }
            if repaired {
                if s.ingestState == .indexed || s.ingestState == .prefixed { s.ingestState = .embedded }
                try? ctx.save()
            }
        }

        for chunk in orderedChunks() {
            if stop() { return }
            guard source() != nil else { return }   // delete race: source gone → abort
            if chunkNeedsEmbed(chunk, currentEmbedder: embedderID), chunk.contextPrefix == nil {
                if let vec = try? await embedder.embed([chunk.text]).first {
                    guard source() != nil else { return }   // re-check after the await
                    chunk.embedding = vec; chunk.embedderID = embedderID
                    chunk.embedderDims = vec.count; chunk.embeddedWithPrefix = false
                    try? ctx.save()
                }
            }
        }
        if let s = source(), s.ingestState == .chunked || s.ingestState == .approxChunked {
            s.ingestState = .embedded; try? ctx.save()
        }
    }

    /// SLOW LANE — LLM quality upgrade (contextual prefixes + section summaries), serial queue,
    /// yields to interactive chat.
    func upgrade(sourceID: UUID, engine: any TextEngine, embedder: MLXEmbeddingProvider,
                 embedderID: String, interactiveActive: @escaping @Sendable () async -> Bool) async {
        cancelled.remove(sourceID)
        let ctx = ModelContext(container)
        let prefixer = ContextualPrefixer(llm: EngineEnrichmentLLM(engine: engine))
        let summarizer = SectionSummarizer(llm: EngineEnrichmentLLM(engine: engine))

        func source() -> Source? {
            try? ctx.fetch(FetchDescriptor<Source>(predicate: #Predicate { $0.id == sourceID })).first
        }
        func stop() -> Bool { cancelled.contains(sourceID) || Task.isCancelled }
        func orderedChunks() -> [Chunk] { source()?.chunks.sorted { $0.orderIndex < $1.orderIndex } ?? [] }
        func yieldToChat() async { while await interactiveActive() { try? await Task.sleep(for: .milliseconds(100)); if Task.isCancelled { return } } }

        guard let s0 = source() else { return }
        let docTitle = s0.title

        // STAGE B — contextual prefix + re-embed enriched text.
        for chunk in orderedChunks() {
            if stop() { return }
            await yieldToChat()
            guard source() != nil else { return }
            if chunk.contextPrefix == nil {
                if let pfx = try? await prefixer.prefix(chunkText: chunk.text, documentTitle: docTitle,
                                                        sectionTitle: chunk.sectionTitle), !pfx.isEmpty {
                    guard source() != nil else { return }
                    chunk.contextPrefix = pfx
                    if let vec = try? await embedder.embed([chunk.enrichedText]).first {
                        guard source() != nil else { return }
                        chunk.embedding = vec; chunk.embedderID = embedderID
                        chunk.embedderDims = vec.count; chunk.embeddedWithPrefix = true
                    }
                    try? ctx.save()
                }
            } else if chunkNeedsEmbed(chunk, currentEmbedder: embedderID) {
                if let vec = try? await embedder.embed([chunk.enrichedText]).first {
                    guard source() != nil else { return }
                    chunk.embedding = vec; chunk.embedderID = embedderID
                    chunk.embedderDims = vec.count; chunk.embeddedWithPrefix = true
                    try? ctx.save()
                }
            }
        }
        if let s = source(), s.ingestState == .embedded { s.ingestState = .prefixed; try? ctx.save() }

        // STAGE C — section summaries (once).
        if let s = source(), s.sectionSummaries.isEmpty {
            if stop() { return }
            let texts = orderedChunks().map(\.text)
            let groups = (try? await summarizer.summarize(chunkTexts: texts)) ?? nil
            if let groups, let s2 = source() {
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
        if let s = source(), s.ingestState == .prefixed { s.ingestState = .indexed; try? ctx.save() }
    }
}
