import SwiftUI
import SwiftData
import Observation
import NotebookCore
import RetrievalKit
import LLMKit

/// Drives a chat session: builds the pipeline from the loaded engine + notebook, runs turns,
/// streams the answer into the UI, and persists messages + citations. `@MainActor` + `@Observable`
/// for SwiftUI. The heavy async work (retrieval + generation) runs off the main actor inside the
/// pipeline; only UI state mutations hop back here.
@MainActor
@Observable
final class ChatViewModel {
    var draft: String = ""
    var streamingAnswer: String = ""
    var progress: ChatProgress? = nil
    var isRunning = false
    var errorMessage: String? = nil

    /// A citation the user tapped, resolved to source text + highlight range for the reader.
    struct OpenSource: Identifiable {
        let id = UUID()
        let title: String
        let fullText: String
        let highlight: Range<Int>?
    }
    var openSource: OpenSource? = nil

    private let context: ModelContext
    private let notebook: Notebook
    private let session: ChatSession
    /// The engine/embedder come from `host` LIVE (not a snapshot) so a model installed AFTER this
    /// VM was built is picked up without rebuilding — the earlier snapshot left the chat stuck on
    /// "Cần cài mô hình AI" until a rebuild that didn't always happen.
    ///
    /// CRITICAL (iOS jetsam on model swap): when a `host` exists we must NOT also hold the snapshot.
    /// The snapshot is a strong `let` ref to the engine actor; if the VM kept it while a notebook is
    /// open, swapping models could nil `host.engine` yet the old engine actor would stay alive here,
    /// so its weights never free, the pre-load memory drain times out, and two 4B models co-reside →
    /// jetsam. The snapshot is therefore only a test seam used when there is no host.
    private var engine: (any TextEngine)? { host?.engine ?? snapshotEngine }
    private var embedder: MLXEmbeddingProvider? { host?.embedder ?? snapshotEmbedder }
    private let snapshotEngine: (any TextEngine)?
    private let snapshotEmbedder: MLXEmbeddingProvider?
    /// Host bracket each turn so background enrichment yields to interactive chat. Held strongly:
    /// host outlives every VM and never retains a VM, so no cycle.
    private let host: EngineHost?

    /// Handle to the in-flight turn so it can be cancelled+awaited before the owning session is
    /// deleted or switched away from. Without this a detached generation would complete and write
    /// a message/citations against a possibly-deleted session (the C1 delete-race class).
    private var turnTask: Task<Void, Never>?

    init(context: ModelContext, notebook: Notebook, session: ChatSession,
         engine: (any TextEngine)?, embedder: MLXEmbeddingProvider?, host: EngineHost? = nil) {
        self.context = context
        self.notebook = notebook
        self.session = session
        // Drop the snapshot when a host is present so the VM never pins the old engine actor across
        // a model swap (see the `engine` computed property). Snapshot survives only as a test seam.
        self.snapshotEngine = host == nil ? engine : nil
        self.snapshotEmbedder = host == nil ? embedder : nil
        self.host = host
    }

    var messages: [ChatMessage] {
        session.messages.sorted { $0.createdAt < $1.createdAt }
    }

    var hasModel: Bool { engine != nil }

    /// Start a turn and await it. Stores a cancellable handle so `cancelActiveTurn()` can stop
    /// generation before the session is torn down. Callers may `await send()` as before.
    func send() async {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isRunning else { return }
        guard engine != nil else { errorMessage = "Chưa cài mô hình AI."; return }

        draft = ""
        let task = Task { [weak self] in
            guard let self else { return }
            await self.runTurn(question: question)
        }
        turnTask = task
        await task.value
    }

    /// Cancel the in-flight turn (if any) and wait for it to fully unwind — including its
    /// `context.save()` catch path — so no write lands after the caller proceeds to delete or
    /// switch the session. Safe to call when idle (no-op).
    func cancelActiveTurn() async {
        turnTask?.cancel()
        _ = await turnTask?.value
        turnTask = nil
    }

    private func runTurn(question: String) async {
        guard let engine else { return }
        isRunning = true
        errorMessage = nil
        streamingAnswer = ""

        // Bracket the turn so enrichment yields to chat; always decremented (defer).
        host?.beginInteractiveTurn()
        defer { host?.endInteractiveTurn() }

        // Persist the user message immediately.
        let userMsg = ChatMessage(role: .user, text: question)
        userMsg.session = session
        context.insert(userMsg)
        session.updatedAt = .now   // recency ordering
        try? context.save()

        // Build the per-turn pipeline (resolver snapshots the notebook's chunks).
        let index = buildIndex()
        let resolver = SwiftDataTargetResolver(context: context, notebookID: notebook.id)
        let queryEmbedder = embedder.map { MLXQueryEmbedder(provider: $0) }
        let service = RetrievalService(
            llm: EngineRetrievalLLM(engine: engine),
            embedder: queryEmbedder,
            index: index,
            resolver: resolver
        )
        let pipeline = ChatPipeline(retrieval: service, engine: engine, language: .vi)
        let hasSources = !notebook.sources.isEmpty

        do {
            let result = try await pipeline.run(
                question: question,
                hasSources: hasSources,
                onProgress: { [weak self] p in Task { @MainActor in self?.progress = p } },
                onChunk: { [weak self] chunk in Task { @MainActor in self?.streamingAnswer += chunk } }
            )
            // Re-check cancellation after the awaits: if the user switched/deleted this session
            // while generating, drop the result instead of writing to a stale session.
            try Task.checkCancellation()
            // Persist the assistant message + citations.
            let msg = ChatMessage(role: .assistant, text: result.answer)
            msg.session = session
            context.insert(msg)
            for c in result.citations {
                let cite = Citation(markerIndex: c.number, targetKind: c.targetKind, targetID: c.targetID)
                cite.message = msg
                context.insert(cite)
            }
            session.updatedAt = .now   // recency ordering
            try? context.save()
        } catch is CancellationError {
            // user cancelled — leave the partial nowhere; drop it.
        } catch {
            errorMessage = "Không tạo được câu trả lời: \(error.localizedDescription)"
        }
        streamingAnswer = ""
        progress = nil
        isRunning = false
        turnTask = nil
    }

    // MARK: - Notes (NotebookLM-style)

    /// The user question that preceded `message` (for note title derivation).
    func questionPreceding(_ message: ChatMessage) -> String? {
        let ordered = messages
        guard let idx = ordered.firstIndex(where: { $0.id == message.id }) else { return nil }
        return ordered[..<idx].last(where: { $0.role == .user })?.text
    }

    /// Save an assistant answer as a Note: title from its question (first ~6 words), body =
    /// answer markdown, citations snapshotted as TEXT (source titles at save time — never live
    /// targets; sources may be deleted later and a dead tap must be impossible).
    @discardableResult
    func saveToNote(_ message: ChatMessage) -> Note {
        let question = questionPreceding(message) ?? "Ghi chú"
        let title = question.split(separator: " ").prefix(6).joined(separator: " ")
        // Snapshot source titles for this message's citations.
        var titles: [String] = []
        for cite in message.citations {
            if let uuid = UUID(uuidString: cite.targetID) {
                if cite.targetKind == .chunk,
                   let chunk = try? context.fetch(FetchDescriptor<Chunk>(
                       predicate: #Predicate { $0.id == uuid })).first,
                   let t = chunk.source?.title { titles.append(t) }
                else if cite.targetKind == .section,
                   let sec = try? context.fetch(FetchDescriptor<SectionSummary>(
                       predicate: #Predicate { $0.id == uuid })).first,
                   let t = sec.source?.title { titles.append(t) }
            }
        }
        let unique = Array(NSOrderedSet(array: titles)) as? [String] ?? titles
        let snapshot = unique.isEmpty ? nil : "Nguồn: " + unique.joined(separator: ", ")
        let note = Note(title: title, markdown: message.text,
                        originSessionID: session.id, citationsSnapshot: snapshot)
        note.notebook = notebook
        context.insert(note)
        try? context.save()
        return note
    }

    /// Resolve a tapped citation number within a message to its source text + highlight.
    func openCitation(number: Int, in message: ChatMessage) {
        guard let cite = message.citations.first(where: { $0.markerIndex == number }) else { return }
        switch cite.targetKind {
        case .chunk:
            guard let uuid = UUID(uuidString: cite.targetID),
                  let chunk = try? context.fetch(FetchDescriptor<Chunk>(
                    predicate: #Predicate { $0.id == uuid })).first,
                  let source = chunk.source else {
                errorMessage = "Nguồn đã bị xoá."
                return
            }
            openSource = OpenSource(title: source.title, fullText: source.fullText,
                                    highlight: chunk.charStart..<chunk.charEnd)
        case .section:
            guard let uuid = UUID(uuidString: cite.targetID),
                  let section = try? context.fetch(FetchDescriptor<SectionSummary>(
                    predicate: #Predicate { $0.id == uuid })).first,
                  let source = section.source else {
                errorMessage = "Nguồn đã bị xoá."
                return
            }
            openSource = OpenSource(title: source.title, fullText: source.fullText, highlight: nil)
        }
    }

    /// Build the in-memory hybrid index from the notebook's persisted chunks.
    private func buildIndex() -> HybridMemoryIndex {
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
